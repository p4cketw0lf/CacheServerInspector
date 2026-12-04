import Foundation

public struct GDMFRelease: Codable, Sendable {
    public let platform: String
    public let productVersion: String
    public let build: String?
    public let postingDate: String?
    public let supportedDevices: [String]
}

private struct GDMFResponse: Decodable {
    struct Entry: Decodable {
        let ProductVersion: String?
        let Build: String?
        let PostingDate: String?
        let SupportedDevices: [String]?
    }
    let PublicAssetSets: [String: [Entry]]?
}

private struct CachedGDMFCatalog: Codable {
    let fetchedAt: Date
    let releases: [GDMFRelease]
}

/// Fetches and caches Apple's public OS release catalog (`https://gdmf.apple.com/v2/pmv`)
/// to enrich cached OS updates and installers with human-readable OS versions and device models.
public actor OSUpdateCatalog {
    public static let shared = OSUpdateCatalog()

    private let cacheFileURL: URL
    private var releases: [GDMFRelease] = []
    private var lastFetched: Date?
    private var loadedFromDisk = false

    public init() {
        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let appCacheDir = cachesDir.appendingPathComponent("CacheServerInspector", isDirectory: true)
        try? FileManager.default.createDirectory(at: appCacheDir, withIntermediateDirectories: true)
        self.cacheFileURL = appCacheDir.appendingPathComponent("gdmf-pmv-cache.json")
    }

    public func match(version: String?, build: String?, uri: String) async -> GDMFRelease? {
        await ensureLoaded()
        guard !releases.isEmpty else { return nil }

        // 1. Exact build match (most accurate)
        if let build, !build.isEmpty {
            if let hit = releases.first(where: { $0.build?.caseInsensitiveCompare(build) == .orderedSame }) {
                return hit
            }
        }

        // 2. Build embedded in URI (e.g., 22A3354 / 26B131)
        let upperURI = uri.uppercased()
        if let hit = releases.first(where: { release in
            guard let b = release.build, b.count >= 5 else { return false }
            return upperURI.contains(b.uppercased())
        }) {
            return hit
        }

        // 3. Exact version match
        if let version, !version.isEmpty {
            let prefersMac = uri.lowercased().contains("mac")
            if let hit = releases.first(where: {
                $0.productVersion == version && (!prefersMac || $0.platform.lowercased().contains("mac"))
            }) {
                return hit
            }
        }

        return nil
    }

    private func ensureLoaded() async {
        if !loadedFromDisk {
            loadedFromDisk = true
            if let data = try? Data(contentsOf: cacheFileURL),
               let cached = try? JSONDecoder().decode(CachedGDMFCatalog.self, from: data) {
                self.releases = cached.releases
                self.lastFetched = cached.fetchedAt
            }
        }

        // Refresh at most once every 24 hours
        if let lastFetched, Date().timeIntervalSince(lastFetched) < 86_400, !releases.isEmpty {
            return
        }

        guard let url = URL(string: "https://gdmf.apple.com/v2/pmv") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(GDMFResponse.self, from: data),
              let sets = decoded.PublicAssetSets else {
            return
        }

        var parsed: [GDMFRelease] = []
        for (platform, entries) in sets {
            for entry in entries {
                guard let ver = entry.ProductVersion, !ver.isEmpty else { continue }
                parsed.append(GDMFRelease(
                    platform: platform,
                    productVersion: ver,
                    build: entry.Build,
                    postingDate: entry.PostingDate,
                    supportedDevices: entry.SupportedDevices ?? []
                ))
            }
        }

        if !parsed.isEmpty {
            self.releases = parsed
            self.lastFetched = Date()
            if let encoded = try? JSONEncoder().encode(CachedGDMFCatalog(fetchedAt: Date(), releases: parsed)) {
                try? encoded.write(to: cacheFileURL, options: .atomic)
            }
        }
    }
}
