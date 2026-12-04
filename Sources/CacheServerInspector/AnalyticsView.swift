import CacheInspectorCore
import Charts
import SwiftUI

private struct BandwidthSeriesPoint: Identifiable {
    let id = UUID()
    let date: Date
    let source: String
    let bytes: Int64
}

struct AnalyticsView: View {
    @Bindable var viewModel: DashboardViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection

                if let windowData = viewModel.currentWindowData {
                    summaryCards(windowData)
                    bandwidthChartCard(windowData)
                    requestsChartCard(windowData)
                } else if viewModel.isLoading {
                    ProgressView("Loading Metrics.db telemetry…")
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    ContentUnavailableView(
                        "No Metrics Available",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Could not read /Library/Application Support/Apple/AssetCache/Metrics/Metrics.db")
                    )
                    .frame(maxWidth: .infinity, minHeight: 260)
                }
            }
            .padding(24)
        }
        .navigationTitle("Analytics")
    }

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Bandwidth & Cache Analytics")
                    .font(.largeTitle.bold())
                Text("Historical transfer telemetry from Apple's Metrics.db")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Time Window", selection: $viewModel.selectedWindow) {
                ForEach(MetricsTimeWindow.allCases) { window in
                    Text(window.rawValue).tag(window)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 240)
        }
    }

    private func summaryCards(_ data: MetricsWindowData) -> some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16)
        ], spacing: 16) {
            MetricCard(
                title: "Served From Cache",
                value: Formatters.bytes(data.totalBytesFromCache),
                subtitle: "WAN bandwidth saved",
                systemImage: "checkmark.seal.fill",
                tint: .green
            )
            MetricCard(
                title: "Fetched From Origin",
                value: Formatters.bytes(data.totalBytesFromOrigin),
                subtitle: "Downloaded from Apple",
                systemImage: "icloud.and.arrow.down",
                tint: .orange
            )
            MetricCard(
                title: "Cache Hit Ratio",
                value: Formatters.percent(data.cacheHitRatio),
                subtitle: "of \(Formatters.bytes(data.totalBytesServed)) total",
                systemImage: "percent",
                tint: .blue
            )
            MetricCard(
                title: "Client Requests",
                value: Formatters.integer(data.totalRequests),
                subtitle: "\(Formatters.integer(data.repliesFromCache)) cache • \(Formatters.integer(data.repliesFromOrigin)) origin",
                systemImage: "arrow.left.arrow.right",
                tint: .purple
            )
        }
    }

    private func bandwidthChartCard(_ data: MetricsWindowData) -> some View {
        let points = buildSeriesPoints(from: data)

        return GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Cache vs. Origin Bandwidth (\(data.window.rawValue))")
                        .font(.headline)
                    Spacer()
                    Text(bucketLabel(for: data.window))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if data.totalBytesServed == 0 {
                    Text("No client traffic recorded during this window.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    Chart(points) { point in
                        BarMark(
                            x: .value("Time", point.date, unit: chartCalendarUnit(for: data.window)),
                            y: .value("Bytes", Double(point.bytes))
                        )
                        .foregroundStyle(by: .value("Source", point.source))
                        .cornerRadius(3)
                    }
                    .chartForegroundStyleScale([
                        "From Cache": Color.green,
                        "From Origin": Color.orange,
                        "From Parent": Color.blue,
                        "From Peer": Color.purple
                    ])
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let v = value.as(Double.self) {
                                    Text(Formatters.compactBytes(v))
                                        .font(.caption2)
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 7))
                    }
                    .chartLegend(position: .top, alignment: .leading)
                    .frame(height: 260)
                }
            }
            .padding(8)
        }
    }

    private func requestsChartCard(_ data: MetricsWindowData) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Client Request Volume (\(data.window.rawValue))")
                        .font(.headline)
                    Spacer()
                    Text("Total: \(Formatters.integer(data.totalRequests)) requests")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Chart(data.buckets) { bucket in
                    AreaMark(
                        x: .value("Time", bucket.startDate),
                        y: .value("Requests", bucket.requests)
                    )
                    .foregroundStyle(.linearGradient(
                        colors: [Color.blue.opacity(0.35), Color.blue.opacity(0.03)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("Time", bucket.startDate),
                        y: .value("Requests", bucket.requests)
                    )
                    .foregroundStyle(Color.blue)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.monotone)
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 170)
            }
            .padding(8)
        }
    }

    private func buildSeriesPoints(from data: MetricsWindowData) -> [BandwidthSeriesPoint] {
        var result: [BandwidthSeriesPoint] = []
        result.reserveCapacity(data.buckets.count * 2)
        for b in data.buckets {
            result.append(BandwidthSeriesPoint(date: b.startDate, source: "From Cache", bytes: b.bytesFromCache))
            result.append(BandwidthSeriesPoint(date: b.startDate, source: "From Origin", bytes: b.bytesFromOrigin))
            if data.hasPeerOrParentTraffic {
                if data.totalBytesFromParent > 0 {
                    result.append(BandwidthSeriesPoint(date: b.startDate, source: "From Parent", bytes: b.bytesFromParent))
                }
                if data.totalBytesFromPeer > 0 {
                    result.append(BandwidthSeriesPoint(date: b.startDate, source: "From Peer", bytes: b.bytesFromPeer))
                }
            }
        }
        return result
    }

    private func chartCalendarUnit(for window: MetricsTimeWindow) -> Calendar.Component {
        switch window {
        case .hours24: return .hour
        case .days7: return .hour
        case .days30: return .day
        }
    }

    private func bucketLabel(for window: MetricsTimeWindow) -> String {
        switch window {
        case .hours24: return "Hourly buckets"
        case .days7: return "6-hour buckets"
        case .days30: return "Daily buckets"
        }
    }
}
