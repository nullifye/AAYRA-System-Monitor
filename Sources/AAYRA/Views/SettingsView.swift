import AppKit
import ServiceManagement
import SwiftUI

/// The Settings window, opened from the gear button or the menu bar icon's right-click menu.
@MainActor
enum SettingsWindow {
    private static var window: NSPanel?

    /// Settings is a non-activating panel, like the floating panel: it comes to the front and takes
    /// keyboard input without activating AAYRA. (On current macOS an app can't force itself active,
    /// and a normal window opened from the floating panel would appear behind the app you're using.)
    static func show() {
        NotificationCenter.default.post(name: .aayraClosePanel, object: nil)
        if window == nil {
            let host = NSHostingController(rootView: SettingsView())
            host.sizingOptions = [.preferredContentSize]
            let panel = NSPanel(
                contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel],
                backing: .buffered, defer: true)
            panel.contentViewController = host
            panel.title = "AAYRA Settings"
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false  // panels hide when their app deactivates by default
            panel.becomesKeyOnlyIfNeeded = false
            panel.setContentSize(host.view.fittingSize)  // size first, so centring uses the real height
            panel.center()
            window = panel
        }
        window?.orderFrontRegardless()  // in front of the app you're using
        window?.makeKey()
    }
}

/// System Settings–style grouped form.
struct SettingsView: View {
    @AppStorage(AppSettings.Key.animateIcon) private var animateIcon = true
    @AppStorage(AppSettings.Key.iconAnimationStyle) private var iconAnimationStyle = AppSettings.IconAnimationStyle.turbine
    @AppStorage(AppSettings.Key.showPercentInMenuBar) private var showPercent = false
    @AppStorage(AppSettings.Key.showNetworkInMenuBar) private var showNetworkSpeed = false
    @AppStorage(AppSettings.Key.showAgentUsageInMenuBar) private var showAgentUsage = false
    @AppStorage(AppSettings.Key.checkForUpdates) private var checkForUpdates = false
    @AppStorage(AppSettings.Key.alertBatteryLow) private var alertBattery = false
    @AppStorage(AppSettings.Key.alertBatteryDrain) private var alertBatteryDrain = false
    @AppStorage(AppSettings.Key.alertBatteryHeat) private var alertBatteryHeat = false
    @AppStorage(AppSettings.Key.alertSSDHealth) private var alertSSD = false
    @AppStorage(AppSettings.Key.alertVPNDisconnect) private var alertVPN = false
    @AppStorage(AppSettings.Key.alertBatteryThreshold) private var alertBatteryThreshold = 20
    @AppStorage(AppSettings.Key.alertDiskFull) private var alertDisk = false
    @AppStorage(AppSettings.Key.alertDiskThresholdGB) private var alertDiskThreshold = 10
    @AppStorage(AppSettings.Key.alertMemoryPressure) private var alertMemory = false
    @AppStorage(AppSettings.Key.alertMemoryCriticalOnly) private var alertMemoryCriticalOnly = false
    @AppStorage(AppSettings.Key.alertCPUBusy) private var alertCPU = false
    @AppStorage(AppSettings.Key.alertCPUMinutes) private var alertCPUMinutes = 5
    private var alerts = AlertCenter.shared
    private var updates = UpdateChecker.shared
    @AppStorage(AppSettings.Key.shortcut) private var shortcut = AppSettings.Shortcut.optionCommandM.rawValue
    @AppStorage(AppSettings.Key.refreshInterval) private var refreshInterval = 1.0
    @AppStorage(AppSettings.Key.temperatureUnit) private var temperatureUnit = AppSettings.TemperatureUnit.system.rawValue
    @AppStorage(AppSettings.Key.fetchPublicIP) private var fetchPublicIP = true
    @AppStorage(AppSettings.Key.showsSection(.cpu)) private var showCPU = true
    @AppStorage(AppSettings.Key.showsSection(.gpu)) private var showGPU = false  // off by default
    @AppStorage(AppSettings.Key.showsSection(.storage)) private var showStorage = true
    @AppStorage(AppSettings.Key.showsSection(.memory)) private var showMemory = true
    @AppStorage(AppSettings.Key.showsSection(.battery)) private var showBattery = true
    @AppStorage(AppSettings.Key.showsSection(.network)) private var showNetwork = true
    @ObservedObject private var widgets = DesktopWidgetController.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let hasBattery = BatteryProvider.sample() != nil
    private let hasGPU = GPUProvider.sample() != nil
    private let version = AppInfo.version

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("AAYRA").font(.title2.weight(.semibold))
                            Text(version)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Text("Menu bar system monitor")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            Section {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Picker("Open panel from any app", selection: $shortcut) {
                    ForEach(AppSettings.Shortcut.allCases, id: \.rawValue) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
            } header: {
                Text("General")
            } footer: {
                Text(
                    "⌥⌘M is also “Minimize All” in many apps; while AAYRA runs, it opens the panel instead. Pick another shortcut if you use that."
                )
                .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Show Widgets on Desktop", isOn: Binding(get: { widgets.enabled }, set: widgets.setEnabled))
                    .disabled(widgets.changing)
                if let failure = widgets.failure {
                    Text(failure).foregroundStyle(.red)
                }
            } header: {
                Text("Desktop Widgets")
            } footer: {
                Text("Use the gear on a widget to add more. Turning this off keeps your layout for next time.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Animate icon", isOn: $animateIcon)
                    .help(
                        iconAnimationStyle == .gauge
                            ? "Follow CPU usage with the gauge needle." : "Spin the turbine with CPU activity.")
                Picker("Animation style", selection: $iconAnimationStyle) {
                    ForEach(AppSettings.IconAnimationStyle.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .help("CPU gauge: the needle points left at 0%, up at 50%, and right at 100%.")
                Toggle("Show CPU percentage", isOn: $showPercent)
                Toggle("Show network speed", isOn: $showNetworkSpeed)
                Toggle("Show Agent Usage", isOn: $showAgentUsage)
            } header: {
                Text("Menu Bar")
            } footer: {
                Text(
                    "Network speed and Agent Usage get their own icons. Agent Usage uses your existing agent sign-ins and local logs; choose agents and drag their rows to reorder them in its panel. Claude Code may ask for Keychain access."
                )
                .foregroundStyle(.secondary)
            }

            Section("Sections") {
                sectionToggle("CPU", symbol: "cpu", color: Palette.cpu, isOn: $showCPU)
                if hasGPU {
                    sectionToggle("GPU", symbol: Palette.gpuSymbol, color: Palette.gpu, isOn: $showGPU)
                }
                sectionToggle("Storage", symbol: "internaldrive.fill", color: Palette.storage, isOn: $showStorage)
                sectionToggle("Memory", symbol: "memorychip", color: Palette.memory, isOn: $showMemory)
                if hasBattery {
                    sectionToggle("Battery", symbol: "battery.75percent", color: Palette.battery, isOn: $showBattery)
                }
                sectionToggle("Network", symbol: "wifi", color: Palette.network, isOn: $showNetwork)
            }

            Section("Data") {
                Picker("Refresh every", selection: $refreshInterval) {
                    Text("1 second").tag(1.0)
                    Text("2 seconds").tag(2.0)
                    Text("5 seconds").tag(5.0)
                }
                Picker("Temperature", selection: $temperatureUnit) {
                    Text("System default").tag(AppSettings.TemperatureUnit.system.rawValue)
                    Text("Celsius (°C)").tag(AppSettings.TemperatureUnit.celsius.rawValue)
                    Text("Fahrenheit (°F)").tag(AppSettings.TemperatureUnit.fahrenheit.rawValue)
                }
            }

            alertsSection

            AgentKeysSection()

            Section {
                Toggle("Show public IP address", isOn: $fetchPublicIP)
            } header: {
                Text("Privacy")
            } footer: {
                Text("When on, AAYRA asks api.ipify.org for your public address when the panel opens.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Check for updates automatically", isOn: $checkForUpdates)
                    .onChange(of: checkForUpdates) { _, on in
                        if on { updates.checkNow() }
                    }
                HStack(spacing: 8) {
                    updateStatus
                    Spacer(minLength: 8)
                    if updates.status == .checking {
                        ProgressView().controlSize(.small)
                    }
                    Button("Check Now") { updates.checkNow() }
                        .disabled(updates.status == .checking)
                }
            } header: {
                Text("Updates")
            } footer: {
                Text(
                    "Asks GitHub once a day whether a newer release exists. Nothing is downloaded or installed, and nothing about you or your Mac is sent."
                )
                .foregroundStyle(.secondary)
            }

            Section("About") {
                HStack {
                    Text("Author")
                    Spacer()
                    Text(AppInfo.author).foregroundStyle(.secondary)
                }
                linkRow(
                    "Source code", symbol: "chevron.left.forwardslash.chevron.right", color: .gray,
                    text: "github.com/nullifye", url: AppInfo.repositoryURL)
                linkRow(
                    "Telegram", symbol: "paperplane.fill", color: .blue,
                    text: "t.me/mohdrafhan", url: AppInfo.authorTelegramURL)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 700)
        .onChange(of: alertEnabledFlags) { old, new in
            if zip(old, new).contains(where: { !$0 && $1 }) { alerts.requestAuthorization() }
        }
    }

    private var alertEnabledFlags: [Bool] {
        [alertBattery, alertBatteryDrain, alertBatteryHeat, alertDisk, alertSSD, alertMemory, alertCPU, alertVPN]
    }

    /// Keep related alerts together; all are off by default.
    private var alertsSection: some View {
        Group {
            if hasBattery {
                Section {
                    Toggle("Low battery", isOn: $alertBattery)
                    if alertBattery {
                        Picker("Alert at", selection: $alertBatteryThreshold) {
                            ForEach([10, 15, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                        }
                    }
                    Toggle("Battery draining on AC", isOn: $alertBatteryDrain)
                    Toggle("Battery temperature ≥ 40°C for 2 minutes", isOn: $alertBatteryHeat)
                } header: {
                    Text("Battery Alerts")
                } footer: {
                    Text("Heat must stay at 40°C or higher for two minutes. It re-arms after cooling below 38°C.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Startup disk almost full", isOn: $alertDisk)
                if alertDisk {
                    Picker("Alert below", selection: $alertDiskThreshold) {
                        ForEach([5, 10, 20, 50], id: \.self) { Text("\($0) GB free").tag($0) }
                    }
                }
                Toggle("SSD SMART warning", isOn: $alertSSD)
            } header: {
                Text("Storage Alerts")
            } footer: {
                Text("SMART alerts require an internal SSD whose health data is available to AAYRA.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("High memory pressure", isOn: $alertMemory)
                if alertMemory {
                    Picker("Alert when pressure is", selection: $alertMemoryCriticalOnly) {
                        Text("High").tag(false)
                        Text("Critical").tag(true)
                    }
                }
                Toggle("CPU busy for a long time", isOn: $alertCPU)
                if alertCPU {
                    Picker("Alert after", selection: $alertCPUMinutes) {
                        ForEach([2, 5, 10, 15], id: \.self) { Text("\($0) minutes above 90%").tag($0) }
                    }
                }
            } header: {
                Text("Performance Alerts")
            }
            Section {
                Toggle("VPN disconnect", isOn: $alertVPN)
            } header: {
                Text("Network Alerts")
            } footer: {
                Text(
                    "AAYRA must first see a VPN connected. It cannot tell an intentional disconnect from a drop. "
                        + "Alerts use macOS notifications and repeat at most every 30 minutes after recovery."
                )
                .foregroundStyle(.secondary)
            }
            if alerts.authorization == .denied, alertEnabledFlags.contains(true) {
                Section("Notification Access") {
                    HStack {
                        Label("Notifications are off for AAYRA", systemImage: "bell.slash.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Settings…") { SystemActions.openNotificationSettings() }
                    }
                }
            }
        }
    }

    /// Result of the last update check, in one line.
    @ViewBuilder
    private var updateStatus: some View {
        switch updates.status {
        case .idle:
            Text(lastCheckedText ?? "Version \(version)").foregroundStyle(.secondary)
        case .checking:
            Text("Checking…").foregroundStyle(.secondary)
        case .upToDate:
            Label("AAYRA \(version) is up to date", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        case .noReleases:
            Text("No releases published yet").foregroundStyle(.secondary)
        case .available(let newVersion, let url):
            Link(destination: url) {
                Label("AAYRA \(newVersion) is available ↗", systemImage: "arrow.down.circle.fill")
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private var lastCheckedText: String? {
        updates.lastChecked.map { "Last checked \($0.formatted(.relative(presentation: .named)))" }
    }

    /// A label with a small icon on the left and a clickable link on the right.
    private func linkRow(_ title: String, symbol: String, color: Color, text: String, url: URL) -> some View {
        HStack(spacing: 8) {
            IconBadge(symbol: symbol, color: color, size: 22)
            Text(title)
            Spacer(minLength: 8)
            Link(text + " ↗", destination: url)
        }
    }

    private func sectionToggle(_ title: String, symbol: String, color: Color, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 8) {
                IconBadge(symbol: symbol, color: color, size: 22)
                Text(title)
            }
        }
    }
}

/// API keys for agents that have no sign-in AAYRA can reuse. A saved key is never shown again: the row
/// only says whether one is saved.
///
/// The key box appears only after Add Key… or Replace…: macOS gives keyboard focus to a window's first
/// text field, and the form would otherwise keep handing it to the first key box on hover and scroll.
private struct AgentKeysSection: View {
    private static let providers: [(kind: AgentUsageStatus.Kind, symbol: String, color: Color, page: URL)] = [
        (.openRouter, "arrow.triangle.branch", .indigo, URL(string: "https://openrouter.ai/settings/keys")!),
        (.zai, "z.square.fill", .cyan, URL(string: "https://z.ai/manage-apikey/apikey-list")!),
        (.ollama, "hare.fill", .gray, URL(string: "https://ollama.com/settings/keys")!),
    ]

    @State private var drafts: [AgentUsageStatus.Kind: String] = [:]
    @State private var saved: [AgentUsageStatus.Kind: Bool] = Dictionary(
        uniqueKeysWithValues: Self.providers.map { ($0.kind, AgentKeyStore.isConfigured($0.kind)) })
    @State private var errors: [AgentUsageStatus.Kind: String] = [:]
    /// The provider whose key box is open, if any.
    @State private var editing: AgentUsageStatus.Kind?
    @FocusState private var focused: AgentUsageStatus.Kind?

    var body: some View {
        Section {
            ForEach(Self.providers, id: \.kind) { provider in
                row(provider.kind, symbol: provider.symbol, color: provider.color, page: provider.page)
            }
        } header: {
            Text("Agent API Keys")
        } footer: {
            Text(
                "Optional, for Agent Usage. Each key is stored only in your Keychain (“\(AgentKeyStore.service)”), used only to read that account's usage from the provider, and never shown, logged or exported. Use a read-only or limited key where the provider offers one. After an AAYRA update, macOS may ask once to allow access."
            )
            .foregroundStyle(.secondary)
        }
    }

    private func row(_ kind: AgentUsageStatus.Kind, symbol: String, color: Color, page: URL) -> some View {
        let draft = Binding(get: { drafts[kind] ?? "" }, set: { drafts[kind] = $0 })
        let isSaved = saved[kind] ?? false
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                IconBadge(symbol: symbol, color: color, size: 22)
                Text(kind.rawValue)
                Text(isSaved ? "Saved" : "Not set").foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if editing != kind {
                    if isSaved {
                        Button("Remove", role: .destructive) { remove(kind) }
                    }
                    Button(isSaved ? "Replace…" : "Add Key…") { startEditing(kind) }
                }
            }
            if editing == kind {
                HStack(spacing: 8) {
                    SecureField("Paste API key", text: draft)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .focused($focused, equals: kind)
                        .onSubmit { save(kind) }
                        .onExitCommand { cancel(kind) }
                    Button("Cancel") { cancel(kind) }
                    Button("Save") { save(kind) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(AgentKeyStore.normalized(draft.wrappedValue) == nil)
                }
                Link("Get a key ↗", destination: page).font(.callout)
            }
            if let error = errors[kind] {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }
        }
    }

    private func startEditing(_ kind: AgentUsageStatus.Kind) {
        if let previous = editing { drafts[previous] = nil }
        errors[kind] = nil
        editing = kind
        // The box exists only after this update, so focus it on the next one.
        DispatchQueue.main.async { focused = kind }
    }

    private func cancel(_ kind: AgentUsageStatus.Kind) {
        drafts[kind] = nil
        errors[kind] = nil
        editing = nil
        focused = nil
    }

    private func save(_ kind: AgentUsageStatus.Kind) {
        do {
            try AgentKeyStore.save(drafts[kind] ?? "", for: kind)
            drafts[kind] = nil
            errors[kind] = nil
            saved[kind] = true
            editing = nil
            focused = nil
            changed(kind)
        } catch .invalid {
            errors[kind] = "That doesn't look like an API key"
        } catch {
            errors[kind] = "Could not save the key to the Keychain"
        }
    }

    private func remove(_ kind: AgentUsageStatus.Kind) {
        do {
            try AgentKeyStore.remove(for: kind)
            errors[kind] = nil
            saved[kind] = false
            changed(kind)
        } catch {
            errors[kind] = "Could not remove the key from the Keychain"
        }
    }

    /// Old numbers may belong to another account, so they are dropped before anything is shown again.
    private func changed(_ kind: AgentUsageStatus.Kind) {
        Task {
            await AgentUsageThrottle.shared.forget(kind)
            NotificationCenter.default.post(name: .aayraAgentKeysChanged, object: kind.slug)
        }
    }
}
