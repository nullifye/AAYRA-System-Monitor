import Testing

@testable import AAYRA

struct SSDHealthTests {
    private func health(
        remaining: Double = 0.9, warning: Bool = false, errors: UInt64 = 0,
        spare: Int = 80, threshold: Int = 10
    ) -> SSDHealth {
        SSDHealth(
            health: remaining, temperatureC: nil, bytesWritten: 0, bytesRead: 0,
            powerOnHours: 0, powerCycles: 0, unsafeShutdowns: 0, mediaErrors: errors,
            availableSpare: spare, availableSpareThreshold: threshold, info: SSDInfo(),
            hasCriticalWarning: warning)
    }

    @Test func onlySMARTFaultsTriggerTheAlert() {
        #expect(!health().hasSMARTWarning)
        #expect(!health(remaining: 0.4).hasSMARTWarning)  // ordinary wear isn't a SMART failure
        #expect(health(warning: true).hasSMARTWarning)
        #expect(health(errors: 1).hasSMARTWarning)
        #expect(!health(spare: 10).hasSMARTWarning)  // at the threshold is not below it
        #expect(health(spare: 9).hasSMARTWarning)
        #expect(health(spare: 9).condition == "Check Drive")
        #expect(!health(spare: 0, threshold: 0).hasSMARTWarning)  // no published threshold
    }

    /// Apple SSDs ship with a 99% spare threshold and report 99% spare when healthy (e.g. AP0256Z).
    @Test func appleSSDAtItsFactoryThresholdIsHealthy() {
        let apple = health(remaining: 0.95, spare: 99, threshold: 99)
        #expect(!apple.hasSMARTWarning)
        #expect(apple.condition == "Good")
        #expect(health(spare: 98, threshold: 99).hasSMARTWarning)
    }
}
