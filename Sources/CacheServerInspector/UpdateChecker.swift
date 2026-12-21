import AppKit
import Foundation
import Observation

struct AvailableUpdate: Sendable {
    let version: String
    let tagName: String
    let releaseNotes: String
    let releasePageURL: URL
    let dmgDownloadURL: URL?
    let dmgFileName: String?
}

enum UpdateState: Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(AvailableUpdate)
    case downloading(version: String)
    case downloaded(fileURL: URL)
    case error(String)
}

private struct GitHubReleaseResponse: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }

    let tag_name: String
    let html_url: String
    let body: String?
    let assets: [Asset]
}

@MainActor
@Observable
final class UpdateChecker {
    static let repoSlug = "p4cketw0lf/CacheServerInspector"
    static let releasesPageURL = URL(string: "https://github.com/\(repoSlug)/releases")!

    var state: UpdateState = .idle
    var showUpdateAlert = false

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    func checkForUpdates(presentAlert: Bool = true) async {
        guard case .idle = state else {
            // Allow re-checking from finished states, not while actively checking/downloading
            switch state {
            case .checking, .downloading:
                return
            default:
                break
            }
            return await performCheck(presentAlert: presentAlert)
        }
        await performCheck(presentAlert: presentAlert)
    }

    private func performCheck(presentAlert: Bool) async {
        state = .checking

        let endpoint = URL(string: "https://api.github.com/repos/\(Self.repoSlug)/releases/latest")!
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CacheServerInspector/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                state = .error("Invalid response from GitHub.")
                if presentAlert { showUpdateAlert = true }
                return
            }

            if http.statusCode == 404 {
                state = .error("No public release found yet (if the repository is private, check GitHub Releases directly).")
                if presentAlert { showUpdateAlert = true }
                return
            }

            guard (200...299).contains(http.statusCode) else {
                state = .error("GitHub returned HTTP \(http.statusCode).")
                if presentAlert { showUpdateAlert = true }
                return
            }

            let release = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
            let remoteVersion = Self.normalizeVersion(release.tag_name)
            let localVersion = Self.normalizeVersion(currentVersion)

            if Self.isNewer(remote: remoteVersion, than: localVersion) {
                let dmgAsset = release.assets.first { $0.name.lowercased().hasSuffix(".dmg") }
                let update = AvailableUpdate(
                    version: remoteVersion,
                    tagName: release.tag_name,
                    releaseNotes: release.body ?? "",
                    releasePageURL: URL(string: release.html_url) ?? Self.releasesPageURL,
                    dmgDownloadURL: dmgAsset.flatMap { URL(string: $0.browser_download_url) },
                    dmgFileName: dmgAsset?.name
                )
                state = .updateAvailable(update)
            } else {
                state = .upToDate(currentVersion: currentVersion)
            }

            if presentAlert {
                showUpdateAlert = true
            }
        } catch {
            state = .error("Could not reach GitHub: \(error.localizedDescription)")
            if presentAlert { showUpdateAlert = true }
        }
    }

    func downloadAndOpenDMG(for update: AvailableUpdate) async {
        guard let downloadURL = update.dmgDownloadURL else {
            NSWorkspace.shared.open(update.releasePageURL)
            return
        }

        state = .downloading(version: update.version)

        do {
            var request = URLRequest(url: downloadURL)
            request.setValue("CacheServerInspector/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (tempURL, response) = try await URLSession.shared.download(for: request)

            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                state = .error("Failed to download DMG. Opening GitHub Releases page instead.")
                NSWorkspace.shared.open(update.releasePageURL)
                return
            }

            let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let fileName = update.dmgFileName ?? "CacheServerInspector-\(update.version).dmg"
            let destURL = downloadsDir.appendingPathComponent(fileName)

            let fm = FileManager.default
            if fm.fileExists(atPath: destURL.path) {
                try? fm.removeItem(at: destURL)
            }
            try fm.moveItem(at: tempURL, to: destURL)

            state = .downloaded(fileURL: destURL)
            // Mount/open the DMG so the user can drag the updated .app into Applications
            NSWorkspace.shared.open(destURL)
        } catch {
            state = .error("Download failed: \(error.localizedDescription)")
            showUpdateAlert = true
        }
    }

    nonisolated static func normalizeVersion(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
    }

    nonisolated static func isNewer(remote: String, than local: String) -> Bool {
        let rParts = remote.split(separator: ".").map { Int($0) ?? 0 }
        let lParts = local.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }
}
