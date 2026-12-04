import CacheInspectorCore
import Charts
import SwiftUI

struct StorageCategorySlice: Identifiable {
    let name: String
    let bytes: Int64
    var id: String { name }
}

struct OverviewView: View {
    let viewModel: DashboardViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection

                if let error = viewModel.errorMessage {
                    GroupBox {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if let status = viewModel.status {
                    kpiGrid(status: status)
                    storageSection(status: status)
                    serviceDetailsSection(status: status, settings: viewModel.settings)
                } else if viewModel.isLoading {
                    ProgressView("Reading Content Caching status…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .padding(24)
        }
        .navigationTitle("Overview")
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Content Caching Overview")
                    .font(.largeTitle.bold())
                Text("Live Apple AssetCache status and storage allocation")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let status = viewModel.status {
                HStack(spacing: 8) {
                    Circle()
                        .fill(status.active ? Color.green : Color.orange)
                        .frame(width: 10, height: 10)
                    Text(status.active ? "Active (\(status.cacheStatus))" : "Inactive (\(status.startupStatus))")
                        .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.6), in: Capsule())
            }
        }
    }

    private func kpiGrid(status: AssetCacheStatus) -> some View {
        let thirtyDay = viewModel.metrics?.windows[.days30]

        return LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16)
        ], spacing: 16) {
            MetricCard(
                title: "Cache Used",
                value: Formatters.bytes(status.actualCacheUsed),
                subtitle: "of \(Formatters.bytes(status.cacheLimit)) limit",
                systemImage: "internaldrive",
                tint: .blue
            )
            MetricCard(
                title: "30-Day Hit Rate",
                value: thirtyDay.map { Formatters.percent($0.cacheHitRatio) } ?? "-",
                subtitle: thirtyDay.map { "\(Formatters.bytes($0.totalBytesFromCache)) from cache" } ?? "No metrics",
                systemImage: "bolt.fill",
                tint: .green
            )
            MetricCard(
                title: "Lifetime Served",
                value: Formatters.bytes(status.totalBytesReturnedToClients),
                subtitle: "Since \(shortDate(status.totalBytesAreSince))",
                systemImage: "arrow.down.circle.fill",
                tint: .indigo
            )
            MetricCard(
                title: "Lifetime Origin",
                value: Formatters.bytes(status.totalBytesStoredFromOrigin),
                subtitle: "Fetched from Apple CDN",
                systemImage: "icloud.and.arrow.down",
                tint: .orange
            )
        }
    }

    private func storageSection(status: AssetCacheStatus) -> some View {
        let slices: [StorageCategorySlice] = status.cacheDetails
            .filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
            .map { StorageCategorySlice(name: $0.key, bytes: $0.value) }

        return GroupBox {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Cache Storage Breakdown")
                        .font(.headline)
                    Spacer()
                    Text("\(Formatters.bytes(status.actualCacheUsed)) used • \(Formatters.bytes(status.cacheFree)) free")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Capacity bar
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: status.usedFraction)
                        .progressViewStyle(.linear)
                        .tint(.blue)
                    HStack {
                        Text(String(format: "%.2f%% of configured cache limit", status.usedFraction * 100.0))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Limit: \(Formatters.bytes(status.cacheLimit))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                if slices.isEmpty {
                    Text("No cached content categories reported yet.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 140)
                } else {
                    HStack(alignment: .center, spacing: 28) {
                        let palette: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .indigo]
                        Chart(Array(slices.enumerated()), id: \.element.id) { index, slice in
                            SectorMark(
                                angle: .value("Bytes", slice.bytes),
                                innerRadius: .ratio(0.58),
                                angularInset: 2
                            )
                            .foregroundStyle(palette[index % palette.count])
                            .cornerRadius(4)
                        }
                        .chartLegend(.hidden)
                        .frame(width: 170, height: 170)

                        VStack(alignment: .leading, spacing: 10) {
                            let total = max(1, slices.reduce(0) { $0 + $1.bytes })
                            ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(palette[index % palette.count])
                                        .frame(width: 9, height: 9)
                                    Text(slice.name)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text(Formatters.bytes(slice.bytes))
                                        .font(.subheadline.monospacedDigit())
                                    Text(Formatters.percent(Double(slice.bytes) / Double(total)))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 48, alignment: .trailing)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(8)
        }
    }

    private func serviceDetailsSection(status: AssetCacheStatus, settings: AssetCacheSettings?) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Service Configuration")
                    .font(.headline)
                    .padding(.bottom, 2)

                DetailRow(label: "Service Version", value: status.version)
                DetailRow(label: "Listening Port", value: "\(status.port)")
                if !status.privateAddresses.isEmpty {
                    DetailRow(label: "Local IP", value: status.privateAddresses.joined(separator: ", "))
                }
                if let settings {
                    DetailRow(label: "Data Path", value: settings.dataPath, monospaced: true)
                    DetailRow(
                        label: "Caching Scope",
                        value: [
                            settings.allowSharedCaching ? "Shared Content" : nil,
                            settings.allowPersonalCaching ? "iCloud Personal" : nil,
                            settings.allowTetheredCaching ? "Tethered Devices" : nil
                        ].compactMap { $0 }.joined(separator: " • ")
                    )
                }
                DetailRow(label: "Server GUID", value: status.serverGUID, monospaced: true)
            }
            .padding(8)
        }
    }

    private func shortDate(_ raw: String) -> String {
        String(raw.prefix(10))
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let subtitle: String
    let systemImage: String
    let tint: Color

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: systemImage)
                        .foregroundStyle(tint)
                }
                Text(value)
                    .font(.title2.bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}

private struct DetailRow: View {
    let label: String
    let value: String
    var monospaced: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(monospaced ? .subheadline.monospaced() : .subheadline)
                .textSelection(.enabled)
                .lineLimit(2)
            Spacer()
        }
    }
}
