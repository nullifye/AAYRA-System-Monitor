import SwiftUI

enum TileSize: String, CaseIterable {
    case small = "Small", medium = "Medium", large = "Large"
    var size: CGSize {
        CGSize(width: self == .small ? 164 : 344, height: self == .large ? 344 : 164)
    }
    static func closest(_ size: CGSize) -> Self {
        if size.height >= 254 { return .large }
        return size.width >= 254 ? .medium : .small
    }
    func placement(topLeft: CGPoint, in bounds: CGRect) -> CGRect {
        func snap(_ distance: CGFloat, _ limit: CGFloat) -> CGFloat {
            let step: CGFloat = 90
            let edge = max(0, limit - 16)
            let grid = max(16, 16 + ((distance - 16) / step).rounded() * step)
            return grid > edge || abs(distance - edge) < abs(distance - grid) ? edge : grid
        }
        let x = snap(topLeft.x - bounds.minX, bounds.width - size.width)
        let y = snap(bounds.maxY - topLeft.y, bounds.height - size.height)
        return CGRect(x: bounds.minX + x, y: bounds.maxY - y - size.height,
                      width: size.width, height: size.height)
    }
}

class Placement: ObservableObject {
    let key: String
    init(key: String) { self.key = key }
    @Published var editing = false
    @Published var format = TileSize.medium
    weak var tile: NSPanel?
    private var target: CGRect?
    private lazy var ghost: NSPanel = {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.contentView = NSHostingView(rootView: RoundedRectangle(cornerRadius: 30)
            .fill(Color(nsColor: .controlAccentColor).opacity(0.18)).overlay(RoundedRectangle(cornerRadius: 30)
                .strokeBorder(Color(nsColor: .controlAccentColor), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))))
        return window
    }()

    func restore(_ window: NSPanel) {
        tile = window
        guard let screen = NSScreen.main else { return }
        let saved = NSRectFromString(UserDefaults.standard.string(forKey: key) ?? "")
        let origin = saved.isEmpty ? window.frame : saved
        let point = CGPoint(x: origin.minX, y: origin.maxY)
        let bounds = NSScreen.screens.first { $0.frame.contains(point) }?.visibleFrame ?? screen.visibleFrame
        let choice = saved.isEmpty ? TileSize.medium : TileSize.closest(saved.size)
        apply(choice.placement(topLeft: point, in: bounds))
    }

    func apply(_ frame: CGRect) {
        format = TileSize.closest(frame.size)
        tile?.setFrame(frame, display: true)
        UserDefaults.standard.set(NSStringFromRect(frame), forKey: key)
    }

    func resize(_ choice: TileSize) {
        guard let tile, let screen = tile.screen ?? NSScreen.main else { return }
        apply(choice.placement(topLeft: CGPoint(x: tile.frame.minX, y: tile.frame.maxY),
                               in: screen.visibleFrame))
    }

    func preview(from start: CGPoint, resizing: Bool) {
        guard let tile else { return }
        let mouse = NSEvent.mouseLocation
        let screen = resizing ? tile.screen : NSScreen.screens.first { $0.frame.contains(mouse) }
        guard let bounds = (screen ?? tile.screen ?? NSScreen.main)?.visibleFrame else { return }
        let dx = mouse.x - start.x, dy = mouse.y - start.y
        let frame = tile.frame
        let choice = resizing ? TileSize.closest(CGSize(width: frame.width + dx, height: frame.height - dy)) : format
        let anchor = CGPoint(x: frame.minX + (resizing ? 0 : dx), y: frame.maxY + (resizing ? 0 : dy))
        let next = choice.placement(topLeft: anchor, in: bounds)
        target = next
        ghost.level = NSWindow.Level(rawValue: tile.level.rawValue + 1)
        ghost.setFrame(next, display: true)
        ghost.orderFrontRegardless()
        tile.alphaValue = 0.55
    }

    func finish(cancel: Bool = false) {
        guard let next = target else { return }
        ghost.orderOut(nil)
        tile?.alphaValue = 1
        target = nil
        if !cancel { apply(next) }
    }
}

struct TileGrip: NSViewRepresentable {
    let placement: Placement
    var resizing = false
    class Grip: NSView {
        var owner: TileGrip!
        var start: CGPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { start = NSEvent.mouseLocation }
        override func mouseDragged(with event: NSEvent) {
            if let start { owner.placement.preview(from: start, resizing: owner.resizing) }
        }
        override func mouseUp(with event: NSEvent) {
            start = nil
            owner.placement.finish()
        }
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: owner.resizing ? .crosshair : .openHand)
        }
    }
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) { view.owner = self }
}
