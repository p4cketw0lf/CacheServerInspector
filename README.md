# Content Caching Inspector

A native macOS SwiftUI app that monitors Apple's Content Caching (`AssetCache`) service, visualizes historical bandwidth and cache hit-rate metrics with Swift Charts, and inspects cached App Store apps, OS updates, system assets, and Aerial media directly from disk.

## Features

- **Overview Dashboard:** Live service status, cache usage vs. configured limit, storage breakdown donut chart, lifetime totals, and service configuration details.
- **Cached Items Inventory:** Searchable, filterable, sortable table of cached assets with category filters, App Store icon/version enrichment (`itunes.apple.com`), Apple OS update catalog matching (`gdmf.apple.com`), readiness verification, and right-click actions (Reveal in Finder, Copy URI/Bundle ID/GUID).
- **Bandwidth & Cache Analytics:** Swift Charts visualizations of Cache vs. Origin (and Parent/Peer) transfers plus client request volume over 24 Hours, 7 Days, and 30 Days from `Metrics.db`.
- **Menu Bar & Startup:** Stays running in the menu bar when the main window is closed, supports silent Launch at Startup, and offers configurable auto-refresh intervals (15s, 30s, 1m, 5m, 15m, or Manual).
- **Safe & Read-Only:** Copies `.db`, `-wal`, and `-shm` files into a temporary directory before querying so Apple's live databases are never locked or modified. Inspects ZIP/FairPlay-IPA central directories and XAR `.pkg` headers directly without decompressing full archives.
- **Privileged Helper (`SMAppService`):** Optional read-only root daemon (`com.cacheserverinspector.helper`) for Macs storing their cache on the internal boot drive (owned by `_assetcache`), with automatic direct-read fallback for readable external drives.

## Building & Packaging

Requires macOS 14+ and Xcode / Swift 6.

```bash
# Fast local native build (auto-detects Developer ID Application cert from Keychain)
./Scripts/build-app.sh --native

# Universal Binary (arm64 + x86_64) + signed DMG
./Scripts/build-app.sh

# Universal Binary + Developer ID signing + Apple Notarization & Stapling
NOTARY_PROFILE="YourKeychainProfile" ./Scripts/build-app.sh
```

Outputs are written to `dist/CacheServerInspector.app` and `dist/CacheServerInspector.dmg`.

## Privacy & Help

See [HELP.md](HELP.md) (also built into the app's **Help & Privacy** tab) for details on how data is gathered, privacy, permissions, and troubleshooting.
