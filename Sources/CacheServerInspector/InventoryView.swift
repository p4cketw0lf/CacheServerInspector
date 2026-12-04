import AppKit
import CacheInspectorCore
import SwiftUI

struct InventoryView: View {
    let viewModel: DashboardViewModel

    @State private var searchText = ""
    @State private var selectedCategory: AssetCategory? = nil
    @State private var selectedAssetID: CachedAsset.ID?
    @State private var sortOrder: [KeyPathComparator<CachedAsset>] = [
        KeyPathComparator(\.expectedBytes, order: .reverse)
    ]

    private var filteredAssets: [CachedAsset] {
        let base = viewModel.inventory.filter { asset in
            if let selectedCategory, asset.category != selectedCategory {
                return false
            }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let matches = asset.displayName.lowercased().contains(q)
                    || (asset.subtitle?.lowercased().contains(q) ?? false)
                    || (asset.bundleID?.lowercased().contains(q) ?? false)
                    || asset.category.rawValue.lowercased().contains(q)
                    || asset.format.rawValue.lowercased().contains(q)
                    || asset.uri.lowercased().contains(q)
                if !matches { return false }
            }
            return true
        }
        return base.sorted(using: sortOrder)
    }

    private var selectedAsset: CachedAsset? {
        guard let selectedAssetID else { return nil }
        return viewModel.inventory.first { $0.id == selectedAssetID }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 12)

            if let error = viewModel.inventoryError {
                permissionOrErrorBanner(error)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
            }

            categoryFilterStrip
                .padding(.horizontal, 24)
                .padding(.bottom, 12)

            Divider()

            if viewModel.isLoading && viewModel.inventory.isEmpty {
                ProgressView("Inspecting cached binaries and AssetInfo.db…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredAssets.isEmpty {
                ContentUnavailableView(
                    viewModel.inventory.isEmpty ? "No Cached Items Found" : "No Matching Items",
                    systemImage: "shippingbox",
                    description: Text(
                        viewModel.inventory.isEmpty
                            ? "Your Content Caching directory currently has no indexed assets."
                            : "Try clearing your search or switching category filters."
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(filteredAssets, selection: $selectedAssetID, sortOrder: $sortOrder) {
                    TableColumn("Name", value: \.displayName) { asset in
                        HStack(spacing: 10) {
                            assetIcon(for: asset)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(asset.displayName)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                if let subtitle = asset.subtitle, !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .width(min: 190, ideal: 250)

                    TableColumn("Category", value: \.category.rawValue) { asset in
                        Label(asset.category.rawValue, systemImage: asset.category.systemImage)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    .width(min: 115, ideal: 135)

                    TableColumn("Version") { asset in
                        Text(versionString(for: asset))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(versionString(for: asset) == "-" ? .secondary : .primary)
                            .lineLimit(1)
                    }
                    .width(min: 75, ideal: 95)

                    TableColumn("Format", value: \.format.rawValue) { asset in
                        Text(asset.format.rawValue)
                            .font(.caption)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .width(min: 105, ideal: 120)

                    TableColumn("Size", value: \.expectedBytes) { asset in
                        Text(Formatters.bytes(asset.expectedBytes))
                            .font(.subheadline.monospacedDigit())
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 70, ideal: 80)

                    TableColumn("Status", value: \.readiness.rawValue) { asset in
                        readinessBadge(asset.readiness)
                    }
                    .width(min: 75, ideal: 85)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: true))
                .contextMenu(forSelectionType: CachedAsset.ID.self) { selectedIDs in
                    if let firstID = selectedIDs.first,
                       let asset = viewModel.inventory.first(where: { $0.id == firstID }) {
                        Button {
                            revealInFinder(asset)
                        } label: {
                            Label("Reveal in Finder", systemImage: "folder")
                        }
                        Divider()
                        Button {
                            copyToClipboard(asset.uri)
                        } label: {
                            Label("Copy URI", systemImage: "link")
                        }
                        if let bundleID = asset.bundleID {
                            Button {
                                copyToClipboard(bundleID)
                            } label: {
                                Label("Copy Bundle ID", systemImage: "app.badge")
                            }
                        }
                        Button {
                            copyToClipboard(asset.guid)
                        } label: {
                            Label("Copy GUID", systemImage: "number")
                        }
                    }
                } primaryAction: { selectedIDs in
                    if let firstID = selectedIDs.first,
                       let asset = viewModel.inventory.first(where: { $0.id == firstID }) {
                        revealInFinder(asset)
                    }
                }
            }

            if let selectedAsset {
                Divider()
                assetDetailBar(selectedAsset)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.bar)
            }
        }
        .navigationTitle("Cached Items")
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Cached Inventory")
                        .font(.largeTitle.bold())
                    if viewModel.isEnriching {
                        ProgressView()
                            .controlSize(.small)
                            .help("Fetching App Store icons & details…")
                    }
                }
                let totalBytes = filteredAssets.reduce(Int64(0)) { $0 + $1.expectedBytes }
                Text("\(filteredAssets.count) of \(viewModel.inventory.count) items • \(Formatters.bytes(totalBytes))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search apps, updates, assets…", text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 220)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var categoryFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "All",
                    count: viewModel.inventory.count,
                    isSelected: selectedCategory == nil
                ) {
                    selectedCategory = nil
                }

                ForEach(AssetCategory.allCases) { category in
                    let count = viewModel.inventory.filter { $0.category == category }.count
                    if count > 0 {
                        FilterChip(
                            title: category.rawValue,
                            count: count,
                            isSelected: selectedCategory == category
                        ) {
                            selectedCategory = (selectedCategory == category) ? nil : category
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func assetIcon(for asset: CachedAsset) -> some View {
        if let iconURL = asset.iconURL {
            AsyncImage(url: iconURL) { phase in
                switch phase {
                case let .success(image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                default:
                    fallbackIcon(for: asset)
                }
            }
        } else {
            fallbackIcon(for: asset)
        }
    }

    private func fallbackIcon(for asset: CachedAsset) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(categoryColor(asset.category).opacity(0.15))
                .frame(width: 28, height: 28)
            Image(systemName: asset.category.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(categoryColor(asset.category))
        }
    }

    private func categoryColor(_ category: AssetCategory) -> Color {
        switch category {
        case .appStore: return .blue
        case .osUpdates: return .purple
        case .systemAssets: return .teal
        case .mediaAerials: return .pink
        case .icloudOther: return .gray
        }
    }

    private func readinessBadge(_ readiness: AssetReadiness) -> some View {
        let color: Color = switch readiness {
        case .ready: .green
        case .partial: .orange
        case .missing, .serviceInactive: .red
        }
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(readiness.rawValue)
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }

    private func versionString(for asset: CachedAsset) -> String {
        switch (asset.version, asset.buildNumber) {
        case let (v?, b?): return "\(v) (\(b))"
        case let (v?, nil): return v
        case let (nil, b?): return b
        case (nil, nil): return "-"
        }
    }

    private func assetDetailBar(_ asset: CachedAsset) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(asset.displayName)
                    .font(.headline)
                if let bundleID = asset.bundleID {
                    Text(bundleID)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    revealInFinder(asset)
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Text("GUID: \(asset.guid)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack(spacing: 16) {
                Text("URI: \(asset.uri)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
                if let accessed = asset.lastAccessed {
                    Text("Last accessed \(accessed.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func revealInFinder(_ asset: CachedAsset) {
        let primaryChunk = (asset.diskPath as NSString).appendingPathComponent("0")
        let targetPath = FileManager.default.fileExists(atPath: primaryChunk) ? primaryChunk : asset.diskPath
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: targetPath)])
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func permissionOrErrorBanner(_ error: String) -> some View {
        GroupBox {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 6) {
                    Text(viewModel.needsPrivilegedHelper ? "Privileged Helper Required for Internal Cache" : "Could Not Read Cache Inventory")
                        .font(.headline)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if viewModel.needsPrivilegedHelper {
                        Text("This Mac's cache directory is owned by _assetcache. Enable the read-only Privileged Helper daemon to inspect AssetInfo.db and cached binaries.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            if viewModel.helperStatus == .requiresApproval {
                                Button("Open Login Items Settings") {
                                    PrivilegedHelperClient.openLoginItemsSettings()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            } else {
                                Button("Enable Full Cache Inspection") {
                                    Task { await viewModel.enablePrivilegedHelper() }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            Button("Retry") {
                                Task { await viewModel.refresh() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer()
            }
            .padding(4)
        }
    }
}

private struct FilterChip: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(isSelected ? Color.white.opacity(0.25) : Color.secondary.opacity(0.15), in: Capsule())
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.12), in: Capsule())
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}
