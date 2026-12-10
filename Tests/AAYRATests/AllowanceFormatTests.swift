import Foundation
import Testing

@testable import AAYRA

struct AllowanceFormatTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)  // 2027-01-15 08:00 UTC, a Friday

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func window(left: Double?, resetIn seconds: TimeInterval = 3_600, dateOnly: Bool = false) -> AgentAllowance {
        .init(
            name: "Weekly", remaining: "\(Int((left ?? 0).rounded()))% remaining",
            resetsAt: now.addingTimeInterval(seconds), resetsAtIsDateOnly: dateOnly, remainingPercent: left)
    }

    @Test func usedAndLeftAlwaysAddUpTo100() {
        #expect(AllowanceFormat.amount(window(left: 51.5), showUsed: false) == "52% left")
        #expect(AllowanceFormat.amount(window(left: 51.5), showUsed: true) == "48% used")
        #expect(AllowanceFormat.amount(window(left: 0), showUsed: true) == "100% used")
        #expect(AllowanceFormat.amount(window(left: 100), showUsed: true) == "0% used")
    }

    @Test func barFillsWithTheChosenSide() {
        #expect(AllowanceFormat.barFraction(left: 30, showUsed: false) == 0.3)
        #expect(abs(AllowanceFormat.barFraction(left: 30, showUsed: true) - 0.7) < 1e-9)
        #expect(AllowanceFormat.barFraction(left: 140, showUsed: true) == 0)
    }

    @Test func dollarBudgetShowsSpendIncludingOverspend() {
        let budget = AgentAllowance(
            name: "Monthly", remaining: "$0.00 of $50.00 remaining", resetsAt: now, remainingPercent: 0,
            spentDollars: 55.5)
        #expect(AllowanceFormat.amount(budget, showUsed: false) == "$0.00 left")
        #expect(AllowanceFormat.amount(budget, showUsed: true) == "$55.50 used")
    }

    @Test func budgetWithoutKnownSpendStaysOnWhatIsLeft() {
        let cached = AgentAllowance(
            name: "Monthly", remaining: "$12.40 of $50.00 remaining", resetsAt: now, remainingPercent: 24.8)
        #expect(AllowanceFormat.amount(cached, showUsed: true) == "$12.40 left")
    }

    @Test func missingPercentShowsTheReportedTextOnce() {
        #expect(AllowanceFormat.amount(window(left: nil), showUsed: true) == "0% remaining")
    }

    @Test func countdownUsesTwoUnitsAndDropsZeros() {
        func countdown(_ seconds: TimeInterval) -> String {
            AllowanceFormat.countdown(to: now.addingTimeInterval(seconds), now: now)
        }
        #expect(countdown(0) == "1m")
        #expect(countdown(30) == "1m")
        #expect(countdown(45 * 60) == "45m")
        #expect(countdown(3_600) == "1h")
        #expect(countdown(4 * 3_600 + 12 * 60) == "4h 12m")
        #expect(countdown(4 * 3_600 + 11 * 60 + 1) == "4h 12m")  // rounds up, never early
        #expect(countdown(2 * 86_400 + 5 * 3_600) == "2d 5h")
        #expect(countdown(17 * 86_400) == "17d")
        #expect(countdown(-60) == "1m")
    }

    @Test func resetCountdownByDefault() {
        #expect(AllowanceFormat.reset(window(left: 50, resetIn: 5_400), clock: false, now: now) == "Resets in 1h 30m")
    }

    @Test func clockShowsTimeTodayWeekdayThisWeekAndDateBeyond() {
        let locale = Locale(identifier: "en_GB")
        func reset(_ seconds: TimeInterval) -> String {
            AllowanceFormat.reset(window(left: 50, resetIn: seconds), clock: true, now: now, calendar: utc, locale: locale)
        }
        let today = reset(8 * 3_600)  // 16:00 Friday
        #expect(today.hasPrefix("Resets ") && today.contains("16:00") && !today.contains("Fri"))
        let thisWeek = reset(3 * 86_400)  // Monday 08:00
        #expect(thisWeek.contains("Mon") && thisWeek.contains("08:00"))
        let beyond = reset(10 * 86_400)  // 25 Jan
        #expect(beyond.contains("Jan") && beyond.contains("25") && beyond.contains("08:00"))
    }

    @Test func dateOnlyResetShowsTheDayInBothModes() {
        let window = window(left: 50, resetIn: 5 * 86_400, dateOnly: true)
        let locale = Locale(identifier: "en_GB")
        let countdown = AllowanceFormat.reset(window, clock: false, now: now, calendar: utc, locale: locale)
        let clock = AllowanceFormat.reset(window, clock: true, now: now, calendar: utc, locale: locale)
        #expect(countdown == clock)
        #expect(countdown.contains("Jan") && countdown.contains("20") && !countdown.contains(":"))
    }

    @Test func oldCachedAllowanceDecodesWithoutSpend() throws {
        let json = #"{"name":"Weekly","remaining":"40% remaining","resetsAt":0,"remainingPercent":40}"#
        let decoded = try JSONDecoder().decode(AgentAllowance.self, from: Data(json.utf8))
        #expect(decoded.spentDollars == nil)
        #expect(decoded.remainingPercent == 40)
    }
}
