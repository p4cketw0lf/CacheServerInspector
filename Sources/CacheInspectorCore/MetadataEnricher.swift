import Foundation

public struct AppStoreMetadata: Codable, Sendable {
    public let trackName: String
    public let bundleId: String?
    public let version: String?
    public let sellerName: String?
    public let artworkUrl100: String?
    public let fetchedAt: Date
}

private struct ITunesResponse: Decodable {
    struct Item: Decodable {
        let trackName: String?
        let bundleId: String?
        let version: String?
        let sellerName: String?
        let artworkUrl100: String?
    }
    let results: [Item]
}

/// Resolves App Store metadata (official name, developer, version, icon URL)
/// via Apple's public iTunes Lookup/Search API with a lightweight local disk cache.
public actor MetadataEnricher {
    public static let shared = MetadataEnricher()

    private var cache: [String: AppStoreMetadata] = [:]
    private let cacheFileURL: URL
    private var loadedFromDisk = false

    public init() {
        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let appCacheDir = cachesDir.appendingPathComponent("CacheServerInspector", isDirectory: true)
        try? FileManager.default.createDirectory(at: appCacheDir, withIntermediateDirectories: true)
        self.cacheFileURL = appCacheDir.appendingPathComponent("itunes-metadata-cache.json")
    }

    public func enrich(assets: [CachedAsset]) async -> [CachedAsset] {
        loadCacheIfNeeded()
        var updated = assets
        var cacheDirty = false

        for idx in updated.indices {
            let asset = updated[idx]

            // 1. OS Updates & Installers: cross-reference gdmf.apple.com
            if asset.category == .osUpdates {
                if let release = await OSUpdateCatalog.shared.match(
                    version: asset.version,
                    build: asset.buildNumber,
                    uri: asset.uri
                ) {
                    if updated[idx].version == nil {
                        updated[idx].version = release.productVersion
                    }
                    if updated[idx].buildNumber == nil {
                        updated[idx].buildNumber = release.build
                    }
                    if updated[idx].displayName.hasSuffix(".ipsw") || updated[idx].displayName.contains("Restore Image") {
                        updated[idx].displayName = "\(release.platform) \(release.productVersion)"
                    }
                    if !release.supportedDevices.isEmpty {
                        let first = release.supportedDevices.prefix(2).joined(separator: ", ")
                        let extra = release.supportedDevices.count > 2 ? " +\(release.supportedDevices.count - 2) more" : ""
                        updated[idx].subtitle = "\(first)\(extra)"
                    }
                }
                continue
            }

            // 2. App Store apps: iTunes Lookup / Search API
            guard asset.category == .appStore else { continue }
            guard !asset.displayName.hasPrefix("App Store App") else { continue }

            let key = asset.bundleID ?? "name:\(asset.displayName.lowercased())"
            let metadata: AppStoreMetadata?

            if let cached = cache[key], Date().timeIntervalSince(cached.fetchedAt) < 7 * 86_400 {
                metadata = cached
            } else {
                metadata = await fetchMetadata(bundleID: asset.bundleID, appName: asset.displayName)
                if let metadata {
                    cache[key] = metadata
                    cacheDirty = true
                }
            }

            if let metadata {
                updated[idx].displayName = metadata.trackName
                if updated[idx].bundleID == nil {
                    updated[idx].bundleID = metadata.bundleId
                }
                if updated[idx].version == nil {
                    updated[idx].version = metadata.version
                }
                updated[idx].developerName = metadata.sellerName
                if let urlStr = metadata.artworkUrl100 {
                    updated[idx].iconURL = URL(string: urlStr)
                }
                var subParts: [String] = []
                if let dev = metadata.sellerName { subParts.append(dev) }
                if let bid = updated[idx].bundleID { subParts.append(bid) }
                if !subParts.isEmpty {
                    updated[idx].subtitle = subParts.joined(separator: " • ")
                }
            }
        }

        if cacheDirty {
            saveCacheToDisk()
        }

        return updated
    }

    private func fetchMetadata(bundleID: String?, appName: String) async -> AppStoreMetadata? {
        if let bundleID, !bundleID.isEmpty,
           let encoded = bundleID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://itunes.apple.com/lookup?bundleId=\(encoded)&country=us") {
            if let item = await requestITunes(url: url, preferredName: appName) {
                return item
            }
        }

        if let encoded = appName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=software&limit=5&country=us") {
            return await requestITunes(url: url, preferredName: appName)
        }

        return nil
    }

    private func requestITunes(url: URL, preferredName: String) async -> AppStoreMetadata? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(ITunesResponse.self, from: data),
              !decoded.results.isEmpty else {
            return nil
        }

        let lowerPreferred = preferredName.lowercased()
        let best = decoded.results.first { ($0.trackName ?? "").lowercased() == lowerPreferred }
            ?? decoded.results.first { ($0.trackName ?? "").lowercased().hasPrefix(lowerPreferred) }
            ?? decoded.results.first

        guard let best, let trackName = best.trackName else { return nil }
        return AppStoreMetadata(
            trackName: trackName,
            bundleId: best.bundleId,
            version: best.version,
            sellerName: best.sellerName,
            artworkUrl100: best.artworkUrl100,
            fetchedAt: Date()
        )
    }

    private func loadCacheIfNeeded() {
        guard !loadedFromDisk else { return }
        loadedFromDisk = true
        guard let data = try? Data(contentsOf: cacheFileURL),
              let decoded = try? JSONDecoder().decode([String: AppStoreMetadata].self, from: data) else {
            return
        }
        cache = decoded
    }

    private func saveCacheToDisk() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: cacheFileURL, options: .atomic)
    }
}
