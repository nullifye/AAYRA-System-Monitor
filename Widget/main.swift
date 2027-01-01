import SwiftUI
import AppKit

final class Readings: ObservableObject {
    private let processor = CPUProvider()
    private let network = NetworkProvider()
    private let diskIO = DiskIOProvider()
    @Published var updated: Date?
    var processorStats: CPUStats?
    var ram: MemoryStats?
    var graphics: GPUStats?
    var power: BatteryStats?
    var disk: DiskStats?
    var cpu: Double? { processorStats?.total }
    var memory: Double? { ram?.usedFraction }
    var gpu: Double? { graphics?.device }
    var battery: Double? { power?.charge }
    var storage: Double? { disk?.usedFraction }
    static let supported = AgentTool.allCases.filter(\.keepsLocalTokens)
    private var detected: Set<AgentTool>
    private var nextDetection = Date.distantPast
    @Published private(set) var preferences: MonitorPreferences
    @Published var followAgents = UserDefaults.standard.object(forKey: "followAgents") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(followAgents, forKey: "followAgents")
            selected = followAgents ? preferences.agents : Self.customAgents() ?? selected
        }
    }

    private static func customAgents() -> Set<AgentTool>? {
        UserDefaults.standard.stringArray(forKey: "tokenAgents").map {
            Set($0.compactMap(AgentTool.init(rawValue:))).intersection(supported)
        }
    }

    init() {
        let found = AgentTool.detectedOnThisMac()
        detected = found
        let initial = MonitorPreferences.load(detected: found)
        preferences = initial
        selected = initial.agents
        if !followAgents { selected = Self.customAgents() ?? initial.agents }
    }

    func syncPreferences() {
        if Date() >= nextDetection {
            detected = AgentTool.detectedOnThisMac()
            nextDetection = Date().addingTimeInterval(60)
        }
        apply(MonitorPreferences.load(detected: detected))
    }

    func apply(_ next: MonitorPreferences) {
        guard next != preferences else { return }
        if preferences.interval != next.interval { history.removeAll() }
        preferences = next
        if followAgents && selected != next.agents { selected = next.agents }
    }

    @Published var selected: Set<AgentTool> {
        didSet {
            if !followAgents { UserDefaults.standard.set(selected.map(\.rawValue), forKey: "tokenAgents") }
            guard oldValue != selected else { return }
            if !selected.contains(.codex) {
                quota = nil
                nextQuota = .distantPast
            }
            tokens = nil
            nextTokens = .distantPast
        }
    }
    var tokens: [AgentTool: AgentTokenUsage]?
    var quota: AgentUsageStatus?
    private var scanning = false
    private var nextTokens = Date.distantPast
    private var nextQuota = Date.distantPast

    func refreshAgents(enabled: Bool) {
        let now = Date()
        let requested = selected
        let scan = enabled && !requested.isEmpty && now >= nextTokens
        let check = enabled && requested.contains(.codex) && now >= nextQuota
        guard !scanning, scan || check else { return }
        scanning = true
        DispatchQueue.global(qos: .utility).async {
            let status = check ? AgentUsageProvider.codex() : nil
            let counts = scan ? AgentLocalTokens.today(for: requested) : nil
            DispatchQueue.main.async { [self] in
                if let counts, requested == self.selected {
                    tokens = counts
                    nextTokens = Date().addingTimeInterval(60)
                }
                if let status, self.selected.contains(.codex) {
                    quota = status
                    nextQuota = Date().addingTimeInterval(60)
                }
                scanning = false
                objectWillChange.send()
            }
        }
    }
    var net = NetworkStats()
    var io = DiskIO()
    private var nextSlowSample = Date.distantPast
    var historyCount: Int { 60 / preferences.interval }
    var history: [Double] = []

    func refresh() {
        processorStats = processor.sample()
        ram = MemoryProvider.sample()
        graphics = GPUProvider.sample()
        if Date() >= nextSlowSample {
            nextSlowSample = Date().addingTimeInterval(10)
            power = BatteryProvider.sample()
            disk = DiskProvider.sample()
        }
        net = network.sample()
        io = diskIO.sample()
        history.append(cpu ?? 0)
        if history.count > historyCount { history.removeFirst() }
        updated = Date()
    }
}

struct DesktopTile: View {
    @ObservedObject var monitor: Readings
    @ObservedObject var placement: Placement
    @ObservedObject var focus: DesktopFocus
    @Environment(\.colorScheme) private var systemScheme
    @State private var hovering = false
    private var showColor: Bool {
        hovering || focus.active(on: placement.tile?.screen) || placement.editing || appearance.value("tint", kind) == "Always"
    }
    let kind: TileKind
    @ObservedObject var appearance = Appearance.shared
    @ObservedObject var collection = widgets
    var style: String { appearance.value("style", kind) }
    var accent: String { appearance.value("accent", kind) }
    var color: Color {
        if !showColor { return Color(white: 0.92) }
        switch accent {
        case "Cyan": return .cyan
        case "Green": return .green
        case "Amber": return .orange
        default: return Color(nsColor: .controlAccentColor)
        }
    }

    func meter(_ title: String, _ fraction: Double?, secondary: Bool = false) -> some View {
        Meter(title: title, value: fraction.map { Int((min(1, max(0, $0)) * 100).rounded()) },
              color: secondary && accent == "Theme" ? color.mix(with: .primary, by: 0.15) : color, style: style)
    }

    func rate(_ value: Double) -> String {
        if value < 1 { return "0 B/s" }
        return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .decimal) + "/s"
    }

    func speeds(_ label: String, _ first: Double, _ second: Double) -> some View {
        HStack {
            Text(label).bold()
            Spacer()
            Text(rate(first)).foregroundStyle(color)
            Text(rate(second)).foregroundStyle(color)
        }.monospacedDigit().font(.callout).lineLimit(1).minimumScaleFactor(0.75)
    }

    var addMenu: some View {
        Menu("Add Widget") {
            ForEach(TileKind.individual, id: \.self) { choice in
                Button(choice.rawValue) { widgets.show(choice) }
            }
        }
    }

    @ViewBuilder var controls: some View {
        Button("Manage Widgets…") { widgets.configure() }
        if kind == .ai || kind == .combined {
            Button("Choose AI Agents…") { widgets.configure(agents: true) }
        }
        if collection.grouped != collection.active {
            Button("Combine All Widgets") { widgets.combine(collection.active) }
        }
        if !collection.grouped.isEmpty {
            Button("Separate All Widgets") { widgets.combine([]) }
        }
        addMenu
        if kind != .combined { Button("Remove Widget") { widgets.remove(kind) } }
        Divider()
        Menu("Style") {
            Button { placement.editing.toggle() } label: {
                Label(placement.editing ? "Done Editing" : "Edit Widget",
                      systemImage: placement.editing ? "checkmark.circle.fill" : "pencil")
            }
            Divider()
            Menu("This Widget") { appearance.options(kind) }
            Menu("All Widgets") { appearance.options(nil) }
            Button("Apply This Look to All") { appearance.apply(kind) }
        }
    }

    @ViewBuilder var overview: some View {
        let small = placement.format == .small
        let large = placement.format == .large
        let sections = monitor.preferences.sections
        if sections.contains(.cpu) { meter("CPU", monitor.cpu) }
        if sections.contains(.memory) { meter("Memory", monitor.memory, secondary: true) }
        if large {
            if sections.contains(.gpu) { meter("GPU", monitor.gpu) }
            if sections.contains(.storage) { meter("Storage", monitor.storage, secondary: true) }
            if sections.contains(.battery), let battery = monitor.battery { meter("Battery", battery) }
            Divider()
            if sections.contains(.storage) { speeds("Disk R/W", monitor.io.readBytesPerSec, monitor.io.writeBytesPerSec) }
            if sections.contains(.cpu) && !placement.editing {
                HStack {
                    Text("CPU history").bold()
                    Spacer()
                    Text("Last minute").foregroundStyle(.secondary)
                }.font(.caption)
                GeometryReader { geo in
                    HStack(alignment: .bottom, spacing: monitor.historyCount > 30 ? 1 : 3) {
                        ForEach(0..<monitor.historyCount, id: \.self) { index in
                            let offset = index + monitor.history.count - monitor.historyCount
                            Capsule().fill(offset < 0 ? Color.clear : color)
                                .frame(height: offset < 0 ? 1 : max(2, geo.size.height * monitor.history[offset]))
                        }
                    }.frame(height: geo.size.height, alignment: .bottom)
                }.frame(maxHeight: 52)
            }
        }
        if sections.contains(.network) && !placement.editing && !small {
            speeds("Net ↓/↑", monitor.net.downloadBytesPerSec, monitor.net.uploadBytesPerSec)
        } else if !placement.editing {
            Text(monitor.updated ?? Date(), style: .time).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        let small = placement.format == .small
        let large = placement.format == .large
        VStack(spacing: small ? 5 : (large ? 7 : 9)) {
            HStack {
                HStack {
                    Image(systemName: "line.3.horizontal").foregroundStyle(color)
                    Text(kind.rawValue).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    if !small, let date = monitor.updated {
                        Text(date, style: .time).font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(height: 24).overlay(TileGrip(placement: placement).help("Drag to move"))
                Menu {
                    controls
                    Divider()
                    Button("Quit AAYRA Widget") {
                        UserDefaults(suiteName: MonitorPreferences.domain)?
                            .set(false, forKey: AppSettings.Key.desktopWidgets)
                        NSApp.terminate(nil)
                    }
                } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Widget settings")
            }
            if kind == .combined {
                combinedContent
            } else if kind == .overview {
                overview
            } else {
                details
            }
            if placement.editing {
                HStack(spacing: 6) {
                    ForEach(TileSize.allCases, id: \.self) { choice in
                        Button { placement.resize(choice) } label: {
                            Text(small ? String(choice.rawValue.prefix(1)) : choice.rawValue)
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                                .background(color.opacity(choice == placement.format ? 0.42 : 0.1), in: Capsule())
                        }.help(choice.rawValue)
                    }
                    Button { placement.editing = false } label: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(color)
                            .frame(width: 20, height: 24)
                    }.accessibilityLabel("Done Editing").help("Done Editing")
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .frame(width: 26, height: 26)
                        .overlay(TileGrip(placement: placement, resizing: true).help("Drag to resize"))
                }
            }
        }
        .font(small ? .caption : .body)
        .buttonStyle(.plain).padding(small ? 11 : 16).frame(maxWidth: .infinity, maxHeight: .infinity)
        .contextMenu {
            controls
            Divider()
            ForEach(TileSize.allCases, id: \.self) { size in
                Button(size.rawValue) { placement.resize(size) }
            }
        }
        .opacity(showColor ? 1 : 0.84)
        .background {
            if showColor {
                Color(nsColor: .windowBackgroundColor).opacity(0.96)
                    .overlay(LinearGradient(colors: [.white.opacity(0.045), .clear],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                // Keep the inactive surface dark even when macOS uses Light appearance.
                Color(white: 0.135).opacity(0.98)
                    .overlay(LinearGradient(stops: [
                        .init(color: .white.opacity(0.055), location: 0),
                        .init(color: .clear, location: 0.08),
                        .init(color: .clear, location: 0.92),
                        .init(color: .white.opacity(0.025), location: 1)
                    ], startPoint: .top, endPoint: .bottom))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30))
        .overlay(RoundedRectangle(cornerRadius: 30).strokeBorder(
            placement.editing ? color : (showColor ? Color(nsColor: .separatorColor) : .white.opacity(0.12))))
        .environment(\.colorScheme, showColor ? systemScheme : .dark)
        .onHover { hovering = $0 }
        .saturation(showColor ? 1 : 0)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let widgets = WidgetCollection()
widgets.start()
app.run()
