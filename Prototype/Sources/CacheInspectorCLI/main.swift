import Foundation

struct FullReport: Encodable {
    let status: AssetCacheStatus
    let settings: AssetCacheSettings
    let metrics: MetricsReport?
    let inventory: [ClassifiedAsset]?
    let inventoryError: String?
}

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
    return formatter.string(fromByteCount: bytes)
}

func pad(_ text: String, to width: Int, alignRight: Bool = false) -> String {
    if text.count >= width {
        return String(text.prefix(width - 1)) + "…"
    }
    let padding = String(repeating: " ", count: width - text.count)
    return alignRight ? padding + text : text + padding
}

let outputJSON = CommandLine.arguments.contains("--json")

do {
    let status = try AssetCacheService.fetchStatus()
    let settings = try AssetCacheService.fetchSettings()
    let metrics = try? MetricsReader.loadReport()

    var inventory: [ClassifiedAsset]?
    var inventoryError: String?
    do {
        inventory = try AssetInventoryReader.loadInventory(
            dataPath: settings.dataPath,
            serviceActive: status.active
        )
    } catch {
        inventoryError = "\(error)"
    }

    if outputJSON {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(FullReport(
            status: status,
            settings: settings,
            metrics: metrics,
            inventory: inventory,
            inventoryError: inventoryError
        ))
        print(String(data: data, encoding: .utf8) ?? "{}")
        exit(0)
    }

    print("=== Apple Content Caching Inspector (Phase 1 Prototype) ===\n")

    // 1. Service Status
    print("SERVICE STATUS")
    print("  Active:        \(status.active ? "Yes (\(status.cacheStatus))" : "No (\(status.startupStatus))")  •  Version \(status.version)")
    print("  Data Path:     \(settings.dataPath)")
    let usedPct = status.cacheLimit > 0 ? (Double(status.actualCacheUsed) / Double(status.cacheLimit)) * 100.0 : 0
    print(String(format: "  Cache Used:    %@ / %@ (%.2f%%)", formatBytes(status.actualCacheUsed), formatBytes(status.cacheLimit), usedPct))
    print("  Lifetime:      \(formatBytes(status.totalBytesReturnedToClients)) served to clients  •  \(formatBytes(status.totalBytesStoredFromOrigin)) from origin (since \(status.totalBytesAreSince))")
    if !status.cacheDetails.isEmpty {
        let breakdown = status.cacheDetails
            .sorted { $0.value > $1.value }
            .map { "\($0.key): \(formatBytes($0.value))" }
            .joined(separator: "  |  ")
        print("  Breakdown:     \(breakdown)")
    }

    // 2. Historical Metrics
    print("\nBANDWIDTH TELEMETRY (Metrics.db)")
    if let metrics {
        print("  Total Records: \(metrics.totalRows)")
        print("  " + pad("Window", to: 12) + pad("From Cache", to: 14, alignRight: true) + pad("From Origin", to: 14, alignRight: true) + pad("Hit Rate", to: 11, alignRight: true) + pad("Requests", to: 11, alignRight: true))
        print("  " + String(repeating: "-", count: 62))
        for w in metrics.windows {
            let hitStr = String(format: "%.1f%%", w.cacheHitRatio * 100.0)
            print("  " + pad(w.label, to: 12)
                + pad(formatBytes(w.bytesFromCacheToClient), to: 14, alignRight: true)
                + pad(formatBytes(w.bytesFromOriginToClient), to: 14, alignRight: true)
                + pad(hitStr, to: 11, alignRight: true)
                + pad("\(w.requestsFromClient)", to: 11, alignRight: true))
        }
    } else {
        print("  Could not read Metrics.db")
    }

    // 3. Cached Inventory
    print("\nCACHED INVENTORY (AssetInfo.db)")
    if let inventory {
        // Category summary
        var byCategory: [AssetCategory: (count: Int, bytes: Int64)] = [:]
        for item in inventory {
            let prev = byCategory[item.category] ?? (0, 0)
            byCategory[item.category] = (prev.count + 1, prev.bytes + item.expectedBytes)
        }
        let summaryLine = AssetCategory.allCases.compactMap { cat -> String? in
            guard let entry = byCategory[cat], entry.count > 0 else { return nil }
            return "\(cat.rawValue): \(entry.count) (\(formatBytes(entry.bytes)))"
        }.joined(separator: "  |  ")
        print("  Items: \(inventory.count)  —  \(summaryLine)\n")

        print("  " + pad("Category", to: 18) + pad("Name", to: 32) + pad("Format", to: 20) + pad("Size", to: 12, alignRight: true) + "  " + pad("Status", to: 8))
        print("  " + String(repeating: "-", count: 94))
        for item in inventory {
            print("  " + pad(item.category.rawValue, to: 18)
                + pad(item.displayName, to: 32)
                + pad(item.format.rawValue, to: 20)
                + pad(formatBytes(item.expectedBytes), to: 12, alignRight: true)
                + "  " + pad(item.readiness.rawValue, to: 8))
        }
    } else if let inventoryError {
        print("  Error: \(inventoryError)")
    }
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
