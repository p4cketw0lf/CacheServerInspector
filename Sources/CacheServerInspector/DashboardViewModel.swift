import CacheInspectorCore
import Foundation
import Observation
import ServiceManagement

enum RefreshInterval: Int, CaseIterable, Identifiable, Sendable {
    case manual = 0
    case seconds15 = 15
    case seconds30 = 30
    case minute1 = 60
    case minutes5 = 300
    case minutes15 = 900

    var id: Int { rawValue }

    var menuTitle: String {
        switch self {
        case .manual: return "Manual Only"
        case .seconds15: return "Every 15 Seconds"
        case .seconds30: return "Every 30 Seconds"
        case .minute1: return "Every 1 Minute"
        case .minutes5: return "Every 5 Minutes"
        case .minutes15: return "Every 15 Minutes"
        }
    }

    var toolbarLabel: String {
        switch self {
        case .manual: return "Auto: Off"
        case .seconds15: return "Auto: 15s"
        case .seconds30: return "Auto: 30s"
        case .minute1: return "Auto: 1m"
        case .minutes5: return "Auto: 5m"
        case .minutes15: return "Auto: 15m"
        }
    }
}

@MainActor
@Observable
final class DashboardViewModel {
    private static let refreshIntervalDefaultsKey = "CacheServerInspector.refreshIntervalSeconds"

    var status: AssetCacheStatus?
    var settings: AssetCacheSettings?
    var metrics: MetricsSnapshot?
    var inventory: [CachedAsset] = []
    var inventoryError: String?
    var needsPrivilegedHelper = false
    var helperStatus: SMAppService.Status = PrivilegedHelperClient.status
    var selectedWindow: MetricsTimeWindow = .days30
    var isLoading = false
    var isEnriching = false
    var refreshInterval: RefreshInterval {
        didSet {
            UserDefaults.standard.set(refreshInterval.rawValue, forKey: Self.refreshIntervalDefaultsKey)
            restartAutoRefreshLoop()
        }
    }
    var lastUpdated: Date?
    var errorMessage: String?

    private var autoRefreshTask: Task<Void, Never>?

    init() {
        let savedRaw = UserDefaults.standard.object(forKey: Self.refreshIntervalDefaultsKey) as? Int
        // Default to Every 1 Minute if never configured
        self.refreshInterval = savedRaw.flatMap(RefreshInterval.init(rawValue:)) ?? .minute1
        restartAutoRefreshLoop()
    }

    private func restartAutoRefreshLoop() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
        let seconds = refreshInterval.rawValue
        guard seconds > 0 else { return }

        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled, let self, self.refreshInterval.rawValue == seconds else { break }
                await self.refresh()
            }
        }
    }

    func enablePrivilegedHelper() async {
        do {
            try PrivilegedHelperClient.register()
        } catch {
            self.inventoryError = error.localizedDescription
        }
        self.helperStatus = PrivilegedHelperClient.status
        if self.helperStatus == .enabled {
            await refresh()
        }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        inventoryError = nil
        needsPrivilegedHelper = false
        helperStatus = PrivilegedHelperClient.status

        let result: Result<(AssetCacheStatus, AssetCacheSettings, MetricsSnapshot?, [CachedAsset], String?, Bool), Error> = await Task.detached(priority: .userInitiated) {
            do {
                let status = try AssetCacheService.fetchStatus()
                let settings = try AssetCacheService.fetchSettings()
                let metrics = try? MetricsReader.loadSnapshot()

                var loadedInventory: [CachedAsset] = []
                var invErr: String?
                var needsHelper = false
                do {
                    loadedInventory = try AssetInventoryReader.loadInventory(
                        dataPath: settings.dataPath,
                        serviceActive: status.active
                    )
                } catch let snapErr as SQLiteSnapshotError {
                    if case .permissionDenied = snapErr {
                        needsHelper = true
                        invErr = snapErr.localizedDescription
                    } else {
                        invErr = snapErr.localizedDescription
                    }
                } catch {
                    invErr = error.localizedDescription
                }

                return .success((status, settings, metrics, loadedInventory, invErr, needsHelper))
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case let .success((newStatus, newSettings, newMetrics, newInventory, invErr, needsHelper)):
            self.status = newStatus
            self.settings = newSettings
            self.metrics = newMetrics
            var finalInventory = newInventory
            var finalInvErr = invErr
            var finalNeedsHelper = needsHelper

            // If direct read hit Permission Denied (e.g. internal boot drive owned by _assetcache),
            // automatically query the SMAppService privileged helper if enabled.
            if needsHelper {
                self.helperStatus = PrivilegedHelperClient.status
                if self.helperStatus == .enabled {
                    do {
                        finalInventory = try await PrivilegedHelperClient.fetchInventory(
                            dataPath: newSettings.dataPath,
                            serviceActive: newStatus.active
                        )
                        finalInvErr = nil
                        finalNeedsHelper = false
                    } catch {
                        finalInvErr = error.localizedDescription
                    }
                }
            }

            self.inventory = finalInventory
            self.inventoryError = finalInvErr
            self.needsPrivilegedHelper = finalNeedsHelper
            self.lastUpdated = Date()
            self.isLoading = false

            if !finalInventory.isEmpty {
                isEnriching = true
                let enriched = await MetadataEnricher.shared.enrich(assets: finalInventory)
                self.inventory = enriched
                isEnriching = false
            }
        case let .failure(error):
            self.errorMessage = error.localizedDescription
            self.isLoading = false
        }
    }

    var currentWindowData: MetricsWindowData? {
        metrics?.windows[selectedWindow]
    }
}
