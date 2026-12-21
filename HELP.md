# Content Caching Inspector - Help & Privacy

## How Data Is Gathered (Read-Only & Safe)

- **Live Service Status:** Reads status and settings from Apple's built-in `AssetCacheManagerUtil` command.
- **Bandwidth Telemetry:** Reads historical transfer metrics from `/Library/Application Support/Apple/AssetCache/Metrics/Metrics.db`.
- **Cached Items & Archive Inspection:** Reads `AssetInfo.db` inside your active Content Caching `DataPath`. To identify apps, OS updates, and system assets without decompressing large files, the app reads only small file headers and ZIP central directories directly from disk.
- **Never Modifies or Locks Live Databases:** Before running any SQLite query, the app copies the database and its `-wal` and `-shm` files into a temporary directory, queries the copy, and deletes the temporary copy immediately afterward. Apple's live Content Caching service is never locked or modified.

## Privacy & Network Activity

- **100% Local Inspection:** All database queries, file inspection, and chart calculations run locally on your Mac. The app includes no analytics, no telemetry, no crash reporters, and no third-party tracking.
- **Optional Apple Catalog Lookups:** To display official App Store icons, developer names, and OS release details, the app makes read-only HTTPS requests to Apple's public `itunes.apple.com` and `gdmf.apple.com` endpoints. Only app names, bundle IDs, or OS build identifiers are queried.
- **Local Metadata Cache:** Resolved App Store metadata is cached locally in `~/Library/Caches/CacheServerInspector/` for 7 days, and Apple's OS catalog is cached for 24 hours to minimize network requests.
- **Manual Update Checks:** When you click **Check for Updates**, the app checks GitHub Releases (`api.github.com`) for a newer version. If an update is available, it can download and open the `.dmg` so you can drag the new version into `Applications`.

## Permissions & Privileged Helper

- **External Drives:** When your Content Cache lives on an external drive readable by your user account, the app inspects cached items directly without requiring admin privileges.
- **Internal Boot Drives:** When Content Caching is stored on the internal drive, macOS restricts the `Data` folder to the `_assetcache` system user. In that case, you can enable the optional read-only Privileged Helper from the Cached Items tab. The helper verifies this app's code signature and Team ID over XPC and only allows reading the active Content Caching `DataPath`.

## Tips & Troubleshooting

- **Not Seeing Recent App Downloads?** Apple devices match your Content Caching server by public IP and local subnet. If a phone, iPad, or Mac is using a VPN, cellular data, iCloud Private Relay, or a different Wi-Fi subnet, downloads will bypass the cache. Small delta updates may also skip caching; testing with a fresh app install on the same local Wi-Fi is the most reliable check.
- **Menu Bar Mode & Startup:** Closing the main window with the red button keeps the app running quietly in the menu bar. Use the **Launch at Startup** switch in the bottom-left sidebar to start silently in the menu bar on login, or choose **Quit** (`Command-Q`) from the menu bar to exit completely.
- **Shortcuts & Context Menu:** Press `Command-R` to refresh immediately, use the **Auto** dropdown in the top-right toolbar to set a refresh interval, and right-click any row in **Cached Items** to **Reveal in Finder** or copy its URI, Bundle ID, or GUID.
