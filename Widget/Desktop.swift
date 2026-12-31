import SwiftUI

final class DesktopFocus: ObservableObject {
    @Published private var clearDisplays: [CGRect] = []

    func active(on screen: NSScreen?) -> Bool {
        guard let screen else { return false }
        return clearDisplays.contains(screen.frame)
    }

    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var clickMonitor: Any?
    private var fastUntil: TimeInterval = 0
    private var wallpaperIDs = Set<Int>()
    private var appIDs = Set<Int>()
    private var occupied: [CGRect] = []
    private var revealClicks: [CGRect] = []
    private var pending: (display: CGRect, color: Bool, until: TimeInterval)?

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didActivateApplicationNotification,
                      NSWorkspace.activeSpaceDidChangeNotification,
                      NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                self?.trackTransition()
            })
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            let point = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
            let hit = event.windowNumber > 0 ? event.windowNumber :
                NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
            self?.clicked(window: hit, display: screen.frame)
        }
        update()
    }

    // React before Window Server finishes moving the windows. Only predict
    // wallpaper toggles when there are windows to hide or bring back.
    private func clicked(window: Int, display: CGRect) {
        let wasClear = clearDisplays.contains(display)
        let wallpaper = wallpaperIDs.contains(window)
        guard wallpaper || (wasClear && appIDs.contains(window)) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        fastUntil = now + 0.55
        if wallpaper && !occupied.contains(display) && !revealClicks.contains(display) {
            update()
            return
        }
        let color = wallpaper && !wasClear
        revealClicks.removeAll { $0 == display }
        if color { revealClicks.append(display) }
        pending = (display, color, now + 0.35)
        if color { clearDisplays.append(display) }
        else { clearDisplays.removeAll { $0 == display } }
    }

    private func trackTransition() {
        fastUntil = ProcessInfo.processInfo.systemUptime + 0.6
        update()
    }

    // During Show Desktop the window list can still contain pre-animation
    // frames. Check the topmost window at a point inside each candidate.
    static func isRevealed(_ windows: [[String: Any]], display: CGRect, visible: CGRect,
                           hitTest: (CGPoint) -> Int) -> Bool {
        var candidates: [CGRect] = []
        var desktopWindows = Set<Int>()
        let desktopLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
        for info in windows {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let number = info[kCGWindowNumber as String] as? Int else { continue }
            if layer <= desktopLayer + 2 {
                desktopWindows.insert(number)
                continue
            }
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
            if layer == 20, info[kCGWindowOwnerName as String] as? String == "Dock",
               frame.insetBy(dx: -1, dy: -1).contains(display) { return true }
            guard layer == 0, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 else { continue }
            let part = frame.intersection(visible)
            if part.width >= 48 && part.height >= 48 { candidates.append(part) }
        }
        return candidates.allSatisfy { rect in
            let hit = hitTest(CGPoint(x: rect.midX, y: rect.midY))
            return hit == 0 || desktopWindows.contains(hit)
        }
    }

    private func update() {
        // Finder can stay frontmost throughout both halves of Show Desktop.
        // Watch window visibility even when no app activation event arrives.
        defer {
            let interval: TimeInterval = ProcessInfo.processInfo.systemUptime < fastUntil ? 1.0 / 60 : 0.1
            if timer?.timeInterval != interval {
                timer?.invalidate()
                let check = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.update() }
                check.tolerance = interval * 0.1
                timer = check
                RunLoop.main.add(check, forMode: .common)
            }
        }
        let screens = NSScreen.screens
        guard let height = screens.first?.frame.maxY,
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly,
                                                        kCGNullWindowID) as? [[String: Any]] else { return }
        wallpaperIDs.removeAll(keepingCapacity: true)
        appIDs.removeAll(keepingCapacity: true)
        var appFrames: [CGRect] = []
        for info in windows {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let id = info[kCGWindowNumber as String] as? Int else { continue }
            if layer == 0, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
               let frame = CGRect(dictionaryRepresentation: bounds) {
                appIDs.insert(id)
                appFrames.append(frame)
            } else if layer <= Int(CGWindowLevelForKey(.desktopIconWindow)) {
                wallpaperIDs.insert(id)
            } else if layer == 20, info[kCGWindowOwnerName as String] as? String == "Dock" {
                wallpaperIDs.insert(id)
            }
        }
        occupied.removeAll(keepingCapacity: true)
        let now = ProcessInfo.processInfo.systemUptime
        // Window Server coordinates originate at the top left of the primary screen.
        let clear = screens.filter { screen in
            let rect = screen.visibleFrame
            let bounds = CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
            let frame = screen.frame
            let display = CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
            if appFrames.contains(where: { $0.intersects(bounds) }) { occupied.append(frame) }
            let revealed = Self.isRevealed(windows, display: display, visible: bounds) { point in
                NSWindow.windowNumber(at: NSPoint(x: point.x, y: height - point.y), belowWindowWithWindowNumber: 0)
            }
            if let prediction = pending, prediction.display == frame {
                if now < prediction.until && prediction.color != revealed { return prediction.color }
                pending = nil
            }
            if !revealed { revealClicks.removeAll { $0 == frame } }
            return revealed
        }.map(\.frame)
        if clear != clearDisplays { clearDisplays = clear }
    }

    deinit {
        timer?.invalidate()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }
}

struct Meter: View {
    let title: String
    let value: Int?
    let color: Color
    let style: String
    var body: some View {
        let fraction = Double(value ?? 0) / 100
        VStack(spacing: 5) {
            HStack {
                Text(title).bold()
                Spacer()
                if style == "Rings" {
                    ZStack {
                        Circle().stroke(color.opacity(0.2), lineWidth: 3)
                        Circle().trim(from: 0, to: fraction)
                            .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }.frame(width: 21, height: 21)
                }
                Text(value.map { "\($0)%" } ?? "—")
                    .font(style == "Numbers" ? .title3.bold() : .headline)
                    .monospacedDigit().foregroundStyle(color)
            }
            if style == "Bars" {
                GeometryReader { geo in
                    Capsule().fill(color.opacity(0.18))
                        .overlay(alignment: .leading) {
                            Capsule().fill(color).frame(width: geo.size.width * fraction)
                        }
                }.frame(height: 5)
            }
        }
    }
}
