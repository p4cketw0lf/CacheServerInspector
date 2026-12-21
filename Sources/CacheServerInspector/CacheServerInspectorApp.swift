import AppKit
import CacheInspectorCore
import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case inventory = "Cached Items"
    case analytics = "Analytics"
    case help = "Help & Privacy"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .inventory: return "shippingbox"
        case .analytics: return "chart.bar.xaxis"
        case .help: return "questionmark.circle"
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenMainWindow: (() -> Void)?
    private var launchedInBackground: Bool {
        CommandLine.arguments.contains("--background")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )

        if launchedInBackground {
            NSApp.setActivationPolicy(.accessory)
            // Hide any auto-created SwiftUI window on silent login startup
            DispatchQueue.main.async {
                for window in NSApp.windows where window.canBecomeMain {
                    window.close()
                }
            }
        } else {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Stay running in the menu bar tray when the user clicks the red close button
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.setActivationPolicy(.regular)
            onOpenMainWindow?()
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    @objc private func handleWindowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow,
              closingWindow.canBecomeMain else {
            return
        }
        DispatchQueue.main.async {
            let hasOtherVisibleMainWindow = NSApp.windows.contains {
                $0 != closingWindow && $0.canBecomeMain && $0.isVisible
            }
            if !hasOtherVisibleMainWindow {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

@main
struct CacheServerInspectorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = DashboardViewModel()
    @State private var updateChecker = UpdateChecker()
    @State private var selectedSection: SidebarSection = .overview
    @State private var launchAtLogin = LaunchAtLoginManager.isEnabled

    var body: some Scene {
        Window("Content Caching Inspector", id: "main") {
            MainWindowContent(
                viewModel: viewModel,
                updateChecker: updateChecker,
                selectedSection: $selectedSection,
                launchAtLogin: $launchAtLogin,
                appDelegate: appDelegate
            )
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates...") {
                    Task { await updateChecker.checkForUpdates(presentAlert: true) }
                }
            }
        }

        MenuBarExtra {
            MenuBarContentView(
                viewModel: viewModel,
                updateChecker: updateChecker,
                launchAtLogin: $launchAtLogin
            )
            .task {
                if viewModel.status == nil {
                    await viewModel.refresh()
                }
            }
        } label: {
            Label(
                "Content Caching",
                systemImage: viewModel.status?.active == true ? "server.rack" : "exclamationmark.triangle"
            )
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct MainWindowContent: View {
    @Bindable var viewModel: DashboardViewModel
    @Bindable var updateChecker: UpdateChecker
    @Binding var selectedSection: SidebarSection
    @Binding var launchAtLogin: Bool
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    private var appVersionLabel: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "v\(short) (\(build))"
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(SidebarSection.allCases, selection: $selectedSection) { section in
                    HStack {
                        Label(section.rawValue, systemImage: section.systemImage)
                        Spacer()
                        if section == .inventory && !viewModel.inventory.isEmpty {
                            Text("\(viewModel.inventory.count)")
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    .tag(section)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Launch at Startup", isOn: Binding(
                        get: { launchAtLogin },
                        set: { newValue in
                            do {
                                try LaunchAtLoginManager.setEnabled(newValue)
                                launchAtLogin = LaunchAtLoginManager.isEnabled
                            } catch {
                                launchAtLogin = LaunchAtLoginManager.isEnabled
                            }
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.caption)

                    Button {
                        switch updateChecker.state {
                        case let .updateAvailable(update):
                            Task { await updateChecker.downloadAndOpenDMG(for: update) }
                        default:
                            Task { await updateChecker.checkForUpdates(presentAlert: true) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            updateButtonIcon
                            Text(updateButtonTitle)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(updateButtonBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(updateButtonForeground)
                    .disabled(isUpdateBusy)
                    .help("Check GitHub Releases for a newer version")

                    Link(destination: URL(string: "https://buymeacoffee.com/thomasjohnston")!) {
                        HStack(spacing: 6) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Text("Buy Me a Coffee")
                                .font(.caption.weight(.medium))
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Support development on Buy Me a Coffee")

                    HStack {
                        Text("Content Caching Inspector")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(appVersionLabel)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .navigationSplitViewColumnWidth(min: 195, ideal: 215)
        } detail: {
            Group {
                switch selectedSection {
                case .overview:
                    OverviewView(viewModel: viewModel)
                case .inventory:
                    InventoryView(viewModel: viewModel)
                case .analytics:
                    AnalyticsView(viewModel: viewModel)
                case .help:
                    HelpView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.isLoading {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Refreshing…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if let lastUpdated = viewModel.lastUpdated {
                    Text("Updated \(lastUpdated.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Menu {
                    Picker("Auto-Refresh Interval", selection: $viewModel.refreshInterval) {
                        ForEach(RefreshInterval.allCases) { interval in
                            Text(interval.menuTitle).tag(interval)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.refreshInterval == .manual ? "timer" : "clock.arrow.2.circlepath")
                            .foregroundStyle(viewModel.refreshInterval == .manual ? Color.secondary : Color.accentColor)
                        Text(viewModel.refreshInterval.toolbarLabel)
                            .font(.subheadline)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Choose how often to refresh cache status, metrics, and inventory")

                Button {
                    Task { await viewModel.refresh() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text("Refresh")
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(viewModel.isLoading)
            }
        }
        .onAppear {
            appDelegate.onOpenMainWindow = {
                openWindow(id: "main")
            }
        }
        .task {
            await viewModel.refresh()
        }
        .alert(updateAlertTitle, isPresented: $updateChecker.showUpdateAlert) {
            updateAlertButtons
        } message: {
            Text(updateAlertMessage)
        }
    }

    private var isUpdateBusy: Bool {
        switch updateChecker.state {
        case .checking, .downloading: return true
        default: return false
        }
    }

    @ViewBuilder
    private var updateButtonIcon: some View {
        switch updateChecker.state {
        case .checking, .downloading:
            ProgressView()
                .controlSize(.mini)
                .frame(width: 12, height: 12)
        case .updateAvailable:
            Image(systemName: "arrow.down.circle.fill")
                .font(.caption)
        default:
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var updateButtonTitle: String {
        switch updateChecker.state {
        case .checking: return "Checking..."
        case let .downloading(version): return "Downloading v\(version)..."
        case let .updateAvailable(update): return "Update to v\(update.version)"
        case .downloaded: return "DMG Opened in Finder"
        default: return "Check for Updates"
        }
    }

    private var updateButtonBackground: Color {
        if case .updateAvailable = updateChecker.state {
            return Color.accentColor
        }
        return Color.secondary.opacity(0.12)
    }

    private var updateButtonForeground: Color {
        if case .updateAvailable = updateChecker.state {
            return .white
        }
        return .secondary
    }

    private var updateAlertTitle: String {
        switch updateChecker.state {
        case let .updateAvailable(update):
            return "Update Available (v\(update.version))"
        case .upToDate:
            return "You're Up to Date"
        case .downloaded:
            return "Update Downloaded"
        case .error:
            return "Update Check"
        default:
            return "Software Update"
        }
    }

    private var updateAlertMessage: String {
        switch updateChecker.state {
        case let .updateAvailable(update):
            return "Version \(update.version) is available (you have v\(updateChecker.currentVersion)). Download and open the DMG to drag the updated app into your Applications folder."
        case let .upToDate(current):
            return "Content Caching Inspector v\(current) is the latest version."
        case let .downloaded(fileURL):
            return "Saved \(fileURL.lastPathComponent) to Downloads and opened it. Drag Content Caching Inspector to Applications to replace the older version."
        case let .error(message):
            return message
        default:
            return ""
        }
    }

    @ViewBuilder
    private var updateAlertButtons: some View {
        switch updateChecker.state {
        case let .updateAvailable(update):
            Button("Download & Open DMG") {
                Task { await updateChecker.downloadAndOpenDMG(for: update) }
            }
            Button("View on GitHub") {
                NSWorkspace.shared.open(update.releasePageURL)
            }
            Button("Later", role: .cancel) {}
        case .error:
            Button("Open GitHub Releases") {
                NSWorkspace.shared.open(UpdateChecker.releasesPageURL)
            }
            Button("OK", role: .cancel) {}
        default:
            Button("OK", role: .cancel) {}
        }
    }
}

private struct MenuBarContentView: View {
    @Bindable var viewModel: DashboardViewModel
    @Bindable var updateChecker: UpdateChecker
    @Binding var launchAtLogin: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let status = viewModel.status {
            Text(status.active ? "Status: Active (\(status.cacheStatus))" : "Status: Inactive")
            Text("Used: \(Formatters.bytes(status.actualCacheUsed)) / \(Formatters.bytes(status.cacheLimit))")
            if let thirtyDay = viewModel.metrics?.windows[.days30] {
                Text("30-Day Hit Rate: \(Formatters.percent(thirtyDay.cacheHitRatio)) (\(Formatters.bytes(thirtyDay.totalBytesFromCache)) saved)")
            }
            if !viewModel.inventory.isEmpty {
                let appCount = viewModel.inventory.filter { $0.category == .appStore }.count
                Text("Cached Items: \(viewModel.inventory.count) (\(appCount) apps)")
            }
        } else {
            Text("Loading Content Caching status…")
        }

        Divider()

        Button("Open Inspector Window") {
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }

        Button("Refresh Now") {
            Task { await viewModel.refresh() }
        }
        .disabled(viewModel.isLoading)

        Button("Check for Updates...") {
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
            Task { await updateChecker.checkForUpdates(presentAlert: true) }
        }

        Menu("Auto-Refresh (\(viewModel.refreshInterval.toolbarLabel))") {
            Picker("Auto-Refresh", selection: $viewModel.refreshInterval) {
                ForEach(RefreshInterval.allCases) { interval in
                    Text(interval.menuTitle).tag(interval)
                }
            }
            .pickerStyle(.inline)
        }

        Toggle("Launch at Login (In Menu Bar)", isOn: Binding(
            get: { launchAtLogin },
            set: { newValue in
                do {
                    try LaunchAtLoginManager.setEnabled(newValue)
                    launchAtLogin = LaunchAtLoginManager.isEnabled
                } catch {
                    launchAtLogin = LaunchAtLoginManager.isEnabled
                }
            }
        ))

        Divider()

        Button("Quit Content Caching Inspector") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
