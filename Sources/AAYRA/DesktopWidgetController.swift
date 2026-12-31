import AppKit
import Combine

/// The optional helper owns the desktop windows and remembers their layout independently.
@MainActor
final class DesktopWidgetController: ObservableObject {
    static let shared = DesktopWidgetController()
    private static let identifier = "local.aayra.desktopwidget"
    private var observation: AnyCancellable?
    private let defaults = UserDefaults.standard
    @Published private(set) var enabled = false
    @Published private(set) var changing = false
    @Published private(set) var failure: String?

    private var helper: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.identifier)
            .first { !$0.isTerminated }
    }

    func start() {
        // Accessory apps can exit without a workspace termination notification.
        observation = NSWorkspace.shared.publisher(for: \.runningApplications, options: [.new])
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let running = self.helper != nil
                if running != self.enabled { self.record(running) }
            }
        if helper != nil {
            // An existing standalone widget was already opened explicitly.
            record(true)
        } else if defaults.bool(forKey: AppSettings.Key.desktopWidgets) {
            setEnabled(true)
        }
    }

    private func record(_ value: Bool) {
        enabled = value
        changing = false
        failure = nil
        defaults.set(value, forKey: AppSettings.Key.desktopWidgets)
    }

    func setEnabled(_ value: Bool) {
        guard !changing else { return }
        failure = nil
        if !value {
            guard let running = helper else { record(false); return }
            changing = running.terminate()
            guard changing else {
                failure = "Couldn’t close the desktop widgets. Try again."
                return
            }
            Task { @MainActor in
                for _ in 0..<30 {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard changing, enabled else { return }
                    if running.isTerminated || helper == nil { record(false); return }
                }
                changing = false
                failure = "The widget is still running. Try again."
            }
            return
        }
        guard helper == nil else { record(true); return }
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/AAYRA Widget.app")
        guard Bundle(url: url)?.bundleIdentifier == Self.identifier else {
            failure = "The desktop widget is missing. Install the complete AAYRA app."
            return
        }
        changing = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] app, error in
            Task { @MainActor in
                guard let self, self.changing else { return }
                self.record(app != nil && error == nil)
                self.failure = error?.localizedDescription
            }
        }
    }
}
