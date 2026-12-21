import SwiftUI

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Help & Privacy")
                        .font(.largeTitle.bold())
                    Text("How Content Caching Inspector works, how it protects your data, and troubleshooting tips")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                helpSection(
                    title: "How Data Is Gathered (Read-Only & Safe)",
                    systemImage: "magnifyingglass.circle.fill",
                    tint: .blue
                ) {
                    HelpBullet(
                        heading: "Live Service Status",
                        body: "Reads status and settings from Apple's built-in AssetCacheManagerUtil command."
                    )
                    HelpBullet(
                        heading: "Bandwidth Telemetry",
                        body: "Reads historical transfer metrics from /Library/Application Support/Apple/AssetCache/Metrics/Metrics.db."
                    )
                    HelpBullet(
                        heading: "Cached Items & Archive Inspection",
                        body: "Reads AssetInfo.db in your active Content Caching DataPath. To identify apps, OS updates, and system assets without decompressing large files, the app reads only small file headers and ZIP central directories directly from disk."
                    )
                    HelpBullet(
                        heading: "Never Modifies or Locks Live Databases",
                        body: "Before running any SQLite query, the app copies the database and its -wal and -shm files into a temporary directory, reads the copy, and deletes the temporary copy immediately afterward. Apple's live Content Caching service is never locked or modified."
                    )
                }

                helpSection(
                    title: "Privacy & Network Activity",
                    systemImage: "hand.raised.fill",
                    tint: .green
                ) {
                    HelpBullet(
                        heading: "100% Local Inspection",
                        body: "All database queries, file inspection, and chart calculations run locally on your Mac. The app includes no analytics, no telemetry, no crash reporters, and no third-party tracking."
                    )
                    HelpBullet(
                        heading: "Optional Apple Catalog Lookups",
                        body: "To display official App Store icons, developer names, and OS release details, the app makes read-only HTTPS requests to Apple's public itunes.apple.com and gdmf.apple.com endpoints. Only app names, bundle IDs, or OS build identifiers are queried."
                    )
                    HelpBullet(
                        heading: "Local Metadata Cache",
                        body: "Resolved App Store metadata is cached locally in ~/Library/Caches/CacheServerInspector/ for 7 days, and Apple's OS catalog is cached for 24 hours to minimize network requests."
                    )
                    HelpBullet(
                        heading: "Manual Update Checks",
                        body: "When you click Check for Updates, the app checks GitHub Releases (api.github.com) for a newer version. If an update is available, it can download and open the DMG so you can drag the new version into Applications."
                    )
                }

                helpSection(
                    title: "Permissions & Privileged Helper",
                    systemImage: "lock.shield.fill",
                    tint: .orange
                ) {
                    HelpBullet(
                        heading: "External Drives",
                        body: "When your Content Cache lives on an external drive readable by your user account, the app inspects cached items directly without requiring admin privileges."
                    )
                    HelpBullet(
                        heading: "Internal Boot Drives",
                        body: "When Content Caching is stored on the internal drive, macOS restricts the Data folder to the _assetcache system user. In that case, you can enable the optional read-only Privileged Helper from the Cached Items tab. The helper verifies this app's code signature and Team ID over XPC and only allows reading the active Content Caching DataPath."
                    )
                }

                helpSection(
                    title: "Tips & Troubleshooting",
                    systemImage: "lightbulb.fill",
                    tint: .purple
                ) {
                    HelpBullet(
                        heading: "Not Seeing Recent App Downloads?",
                        body: "Apple devices match your Content Caching server by public IP and local subnet. If a phone, iPad, or Mac is using a VPN, cellular data, iCloud Private Relay, or a different Wi-Fi subnet, downloads will bypass the cache. Small delta updates may also skip caching; testing with a fresh app install on the same local Wi-Fi is the most reliable check."
                    )
                    HelpBullet(
                        heading: "Menu Bar Mode & Startup",
                        body: "Closing the main window with the red button keeps the app running quietly in the menu bar. Use the Launch at Startup switch in the bottom-left sidebar to start silently in the menu bar on login, or choose Quit (Command-Q) from the menu bar to exit completely."
                    )
                    HelpBullet(
                        heading: "Shortcuts & Context Menu",
                        body: "Press Command-R to refresh immediately, use the Auto dropdown in the top-right toolbar to set a refresh interval, and right-click any row in Cached Items to Reveal in Finder or copy its URI, Bundle ID, or GUID."
                    )
                }

                helpSection(
                    title: "Support Development",
                    systemImage: "cup.and.saucer.fill",
                    tint: .orange
                ) {
                    HStack(alignment: .center, spacing: 12) {
                        Text("Content Caching Inspector is free and built for the Mac community. If you find it useful, you can support ongoing development with a coffee.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Link(destination: URL(string: "https://buymeacoffee.com/thomasjohnston")!) {
                            Label("Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Help & Privacy")
    }

    private func helpSection<Content: View>(
        title: String,
        systemImage: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .foregroundStyle(tint)
                        .font(.title3)
                    Text(title)
                        .font(.headline)
                }
                Divider()
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }
}

private struct HelpBullet: View {
    let heading: String
    let bodyText: String

    init(heading: String, body: String) {
        self.heading = heading
        self.bodyText = body
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(heading)
                .font(.subheadline.weight(.semibold))
            Text(bodyText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
