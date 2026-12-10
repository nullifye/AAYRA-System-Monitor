import Foundation

/// How agent allowances read in the Agent Usage panel: as an amount left or used, with the reset as a
/// countdown or a clock time. Both choices are display-only; the stored values never change.
enum AllowanceFormat {
    /// The percentage to show for `percentLeft`, e.g. 52 left or 48 used. Used is derived from the rounded
    /// amount left, so the two sides always add up to 100.
    static func percent(left percentLeft: Double, showUsed: Bool) -> Int {
        let left = Int(percentLeft.rounded())
        return showUsed ? 100 - left : left
    }

    /// "52% left", "48% used", "$12.40 left" or "$37.60 used". A side that can't be derived, such as the
    /// spend of a budget cached by an older build, falls back to what is known, labelled as such.
    static func amount(_ allowance: AgentAllowance, showUsed: Bool) -> String {
        if allowance.remaining.hasPrefix("$") {
            if showUsed, let spent = allowance.spentDollars {
                return String(format: "$%.2f used", spent)
            }
            return String(allowance.remaining.prefix { $0 != " " }) + " left"
        }
        guard let left = allowance.remainingPercent else { return allowance.remaining }
        return "\(percent(left: left, showUsed: showUsed))% \(showUsed ? "used" : "left")"
    }

    /// How full the bar is: the share left, or the share used.
    static func barFraction(left percentLeft: Double, showUsed: Bool) -> Double {
        let left = min(100, max(0, percentLeft)) / 100
        return showUsed ? 1 - left : left
    }

    /// "45m", "4h 12m", "2d 5h", "17d": the largest unit and the next one down, leaving out a zero.
    /// Rounds up to the minute, so a window never reads as reset before it has.
    static func countdown(to date: Date, now: Date) -> String {
        let minutes = max(1, Int((max(0, date.timeIntervalSince(now)) / 60).rounded(.up)))
        let days = minutes / 1_440
        let hours = minutes % 1_440 / 60
        let mins = minutes % 60
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h" }
        return "\(mins)m"
    }

    /// "Resets in 4h 12m", or with `clock`: "Resets 4:00 PM" today, "Resets Wed 4:00 PM" within the week,
    /// "Resets Jan 20, 4:00 PM" beyond. A date-only reset shows the day in both modes: a countdown or time
    /// would invent hours the server never gave.
    static func reset(
        _ allowance: AgentAllowance, clock: Bool, now: Date,
        calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent
    ) -> String {
        let date = allowance.resetsAt
        if allowance.resetsAtIsDateOnly {
            return "Resets \(date.formatted(style(locale, calendar).month(.abbreviated).day()))"
        }
        guard clock else { return "Resets in \(countdown(to: date, now: now))" }
        let base = style(locale, calendar)
        if calendar.isDate(date, inSameDayAs: now) {
            return "Resets \(date.formatted(base.hour().minute()))"
        }
        let startOfToday = calendar.startOfDay(for: now)
        if let weekOut = calendar.date(byAdding: .day, value: 7, to: startOfToday), date < weekOut {
            return "Resets \(date.formatted(base.weekday(.abbreviated).hour().minute()))"
        }
        return "Resets \(date.formatted(base.month(.abbreviated).day().hour().minute()))"
    }

    private static func style(_ locale: Locale, _ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }
}
