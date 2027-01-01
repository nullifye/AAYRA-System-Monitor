import SwiftUI

enum TileKind: String, CaseIterable {
    case combined = "Combined"
    static let individual = allCases.filter { $0 != .combined }
    case overview = "AAYRA", ai = "AI Usage", cpu = "CPU", gpu = "GPU"
    case memory = "Memory", storage = "Storage", battery = "Battery", network = "Network"
}

final class WidgetCollection: ObservableObject {
    @Published private(set) var active = Set<TileKind>()
    @Published private(set) var grouped = Set<TileKind>()
    private var settings: NSWindow?
    func configure(agents: Bool = false) {
        // Let the desktop panel's menu finish tracking before ordering the settings window.
        DispatchQueue.main.async { [self] in presentSettings(agents: agents) }
    }

    private func presentSettings(agents: Bool) {
        let window = settings ?? NSPanel(contentRect: CGRect(x: 0, y: 0, width: 420, height: 480),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "AAYRA Widget Settings"
        window.contentView = NSHostingView(rootView: WidgetSettings(collection: self, readings: readings,
            page: agents ? 1 : 0))
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        if !window.isVisible || window.screen == nil || !window.isOnActiveSpace {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let bounds = screen?.visibleFrame {
                window.setFrameOrigin(CGPoint(x: bounds.midX - window.frame.width / 2,
                                              y: bounds.midY - window.frame.height / 2))
            }
        }
        settings = window
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    let readings = Readings()
    let focus = DesktopFocus()
    private var windows: [TileKind: NSPanel] = [:]
    private let defaults = UserDefaults.standard

    func start() {
        readings.refresh()
        let names = defaults.stringArray(forKey: "tiles") ?? []
        let legacyOnly = names.contains("Codex") && !names.contains("AI Usage")
        if legacyOnly, let frame = defaults.string(forKey: "frame.Codex") {
            defaults.set(frame, forKey: "frame.AI Usage")
            defaults.set(true, forKey: "placed.frame.AI Usage")
        }
        func migrate(_ name: String) -> TileKind? {
            name == "Codex" && legacyOnly ? .ai : TileKind(rawValue: name)
        }
        let saved = names.compactMap(migrate)
        active = Set(saved).intersection(TileKind.individual)
        if active.isEmpty { active = [.overview] }
        grouped = Set((defaults.stringArray(forKey: "grouped") ?? []).compactMap(migrate)).intersection(active)
        reconcile()
        var elapsed = 0
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in
            readings.syncPreferences()
            elapsed += 1
            if elapsed >= readings.preferences.interval {
                readings.refresh()
                elapsed = 0
            }
            refreshAgents()
        }
    }

    func refreshAgents() {
        readings.refreshAgents(enabled: active.contains(.ai))
    }

    func reconcile() {
        var visible = active.subtracting(grouped)
        if !grouped.isEmpty { visible.insert(.combined) }
        for kind in Set(windows.keys).subtracting(visible) {
            windows.removeValue(forKey: kind)?.orderOut(nil)
        }
        // Restore individual frames first so the combined tile finds a free spot.
        if visible.contains(.combined), visible != Set(windows.keys) {
            windows.removeValue(forKey: .combined)?.orderOut(nil)
        }
        for kind in TileKind.individual + [.combined] where visible.contains(kind) && windows[kind] == nil {
            create(kind)
        }
        defaults.set(TileKind.individual.filter(active.contains).map(\.rawValue), forKey: "tiles")
        defaults.set(TileKind.individual.filter(grouped.contains).map(\.rawValue), forKey: "grouped")
        refreshAgents()
    }

    func combine(_ selection: Set<TileKind>) {
        grouped = selection.intersection(active)
        reconcile()
    }

    func remove(_ kind: TileKind) {
        if kind == .combined { combine([]); return }
        active.remove(kind)
        grouped.remove(kind)
        if active.isEmpty { active.insert(.overview) }
        reconcile()
    }

    func show(_ kind: TileKind) {
        guard kind != .combined else { return }
        active.insert(kind)
        reconcile()
    }

    private func create(_ kind: TileKind) {
        let key = kind == .overview ? "desktopFrame" : "frame." + kind.rawValue
        let placement = Placement(key: key)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: TileSize.medium.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.hasShadow = false
        let host = NSHostingView(rootView: DesktopTile(monitor: readings, placement: placement,
                                                        focus: focus, kind: kind))
        host.sizingOptions = []
        panel.contentView = host
        if kind == .combined && defaults.string(forKey: key) == nil {
            let bounds = NSScreen.main?.visibleFrame ?? panel.frame
            defaults.set(NSStringFromRect(TileSize.large.placement(topLeft:
                CGPoint(x: bounds.minX + 16, y: bounds.maxY - 16), in: bounds)), forKey: key)
        }
        placement.restore(panel)
        if let bounds = NSScreen.main?.visibleFrame,
           defaults.bool(forKey: "placed." + key) == false || windows.values.contains(where: { $0.frame.intersects(panel.frame) }) {
            if kind != .overview || !windows.isEmpty {
                let size = placement.format
                search: for x in stride(from: bounds.minX + 16, to: bounds.maxX - size.size.width, by: 180) {
                    for y in stride(from: bounds.maxY - 16, to: bounds.minY + size.size.height, by: -180) {
                        let rect = size.placement(topLeft: CGPoint(x: x, y: y), in: bounds)
                        if !windows.values.contains(where: { $0.frame.intersects(rect) }) {
                            placement.apply(rect)
                            break search
                        }
                    }
                }
            }
        }
        defaults.set(true, forKey: "placed." + key)
        windows[kind] = panel
        panel.orderFrontRegardless()
    }
}
