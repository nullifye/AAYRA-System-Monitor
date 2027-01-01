import Foundation
import Testing

@testable import AAYRA

@MainActor
struct DesktopWidgetControllerTests {
    @Test(arguments: [true, false])
    func helperLifecyclePreservesPreference(saved: Bool) {
        let domain = "AAYRA.WidgetTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let controller = DesktopWidgetController(defaults: defaults)
        #expect(!controller.restoreOnLaunch)
        defaults.set(saved, forKey: AppSettings.Key.desktopWidgets)

        controller.helperStateChanged(true)
        #expect(controller.enabled)
        #expect(controller.restoreOnLaunch == saved)
        controller.helperStateChanged(false)
        #expect(!controller.enabled)
        let relaunched = DesktopWidgetController(defaults: defaults)
        #expect(relaunched.restoreOnLaunch == saved)
    }
}
