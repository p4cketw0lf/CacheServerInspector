import Foundation

/// Manages auto-launching the app in the menu bar tray at user login via a
/// per-user LaunchAgent plist (`~/Library/LaunchAgents/com.local.CacheServerInspector.plist`).
/// Using a LaunchAgent works reliably with ad-hoc signed builds and passes `--background`
/// so the app starts silently in the menu bar without popping a window on boot.
@MainActor
enum LaunchAtLoginManager {
    static let label = "com.cacheserverinspector.app"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) throws {
        let fm = FileManager.default
        if enabled {
            let agentsDir = plistURL.deletingLastPathComponent()
            try fm.createDirectory(at: agentsDir, withIntermediateDirectories: true)

            let executablePath = Bundle.main.executablePath ?? CommandLine.arguments[0]
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [executablePath, "--background"],
                "RunAtLoad": true,
                "KeepAlive": false,
                "ProcessType": "Interactive"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
        } else {
            if fm.fileExists(atPath: plistURL.path) {
                try fm.removeItem(at: plistURL)
            }
        }
    }
}
