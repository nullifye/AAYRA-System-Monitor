import Foundation

/// Allowances and account facts parsed from one response.
struct AgentReading: Equatable, Sendable {
    var allowances: [AgentAllowance] = []
    var facts: [AgentFact] = []

    var isEmpty: Bool { allowances.isEmpty && facts.isEmpty }
}

/// Amp and Antigravity are read through their own CLIs, so AAYRA never touches their sign-ins. OpenRouter,
/// Z.ai and Ollama are read with an API key the user saved in Settings (see `AgentKeyStore`).
///
/// Response formats follow openusage (github.com/robinebers/openusage, MIT), which documents them.
/// A window with no reset time is shown as a fact, never as an allowance with an invented reset.
extension AgentAccountUsage {
    static let missingKey = "Add an API key in Settings → Agent API Keys"

    // MARK: Amp

    static func ampCandidates(_ paths: AgentPaths) -> [URL] {
        [
            paths.home.appendingPathComponent(".local/bin/amp"), paths.home.appendingPathComponent(".amp/bin/amp"),
            URL(fileURLWithPath: "/opt/homebrew/bin/amp"), URL(fileURLWithPath: "/usr/local/bin/amp"),
        ]
    }

    /// Runs `amp usage`, which prints the account's balances as text using Amp's own sign-in.
    static func amp(now: Date = Date(), paths: AgentPaths = .init()) async -> AgentUsageStatus {
        guard let executable = CLIRunner.executable(ampCandidates(paths)) else {
            return .unavailable(.amp, "Amp CLI not found")
        }
        let gate = AgentUsageThrottle.shared
        switch await gate.admit(.amp, now: now) {
        case .reuse(let status): return status
        case .throttled(let retry): return await failed(.amp, rateLimitedUntil: retry, now: now)
        case .request: break
        }
        let status: AgentUsageStatus
        if let result = await CLIRunner.run(
            executable, arguments: ["usage"], extraEnvironment: ["NO_COLOR": "1", "TERM": "dumb"], timeout: 20)
        {
            if result.timedOut {
                status = await failed(.amp, reason: "Amp CLI did not answer in time", now: now)
            } else if result.status != 0 {
                status = await failed(.amp, reason: "Amp CLI could not read usage; check `amp login`", now: now)
            } else {
                let reading = parseAmp(result.output, now: now)
                status =
                    reading.isEmpty
                    ? await failed(.amp, reason: "Amp CLI output was not recognised", now: now)
                    : .init(kind: .amp, allowances: reading.allowances, detail: "", checkedAt: Date(), facts: reading.facts)
            }
        } else {
            status = await failed(.amp, reason: "Could not start the Amp CLI", now: now)
        }
        await gate.record(status)
        return status
    }

    /// `amp usage` text, e.g.
    ///
    ///     Signed in as name@example.com (name)
    ///     Amp Megawatt Tier: agent usage $19.98 of $20.00 remaining (100%), orb usage 737.6h of 750h a1.small
    ///       orb hours remaining (98%) - period 2026-11-09 to 2026-12-09, ends in 29 days
    ///     Amp Free: 61% remaining today (resets daily)
    ///     Individual credits: $57.45 remaining (set up auto-reload to avoid running out)
    ///
    /// The "Signed in as" line is ignored: the address is never shown or stored.
    static func parseAmp(_ raw: String, now: Date) -> AgentReading {
        let ansi = try? Regex(#"\x1B\[[0-9;?]*[ -/]*[@-~]"#)
        var text = ansi.map { raw.replacing($0, with: "") } ?? raw
        text = text.replacingOccurrences(of: "**", with: "")
        func amount(_ text: Substring) -> Double? {
            Double(text.replacingOccurrences(of: ",", with: "")).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
        var reading = AgentReading()
        var plan: String?
        // The tier's billing period dates both of its allowances; Amp gives days, not times.
        let periodEnd = text.firstMatch(of: #/period \d{4}-\d{2}-\d{2} to (?<end>\d{4}-\d{2}-\d{2})/#)
            .flatMap { dateOnly(String($0.end)) }
            .flatMap { $0 > now && $0 < now.addingTimeInterval(40 * 86_400) ? $0 : nil }
        func add(_ name: String, remaining: String, left: Double, limit: Double, spent: Double? = nil, factValue: String) {
            let percent = min(100, max(0, left / limit * 100))
            if let periodEnd {
                reading.allowances.append(
                    .init(
                        name: name, remaining: remaining, resetsAt: periodEnd, resetsAtIsDateOnly: true,
                        remainingPercent: percent, spentDollars: spent))
            } else {
                reading.facts.append(.init(label: name, value: factValue))
            }
        }
        if let tier = text.firstMatch(
            of: #/Amp (?<plan>[^\n]+?) Tier: agent usage \$(?<left>[0-9.,]+) of \$(?<limit>[0-9.,]+) remaining/#),
            let left = amount(tier.left), let limit = amount(tier.limit), limit > 0
        {
            plan = String(tier.plan).trimmingCharacters(in: .whitespaces)
            add(
                "Agent usage", remaining: String(format: "$%.2f of $%.2f remaining", left, limit), left: left, limit: limit,
                spent: max(0, limit - left), factValue: String(format: "$%.2f of $%.2f left", left, limit))
            if let orb = text.firstMatch(of: #/orb usage (?<left>[0-9.,]+)h of (?<limit>[0-9.,]+)h/#),
                let orbLeft = amount(orb.left), let orbLimit = amount(orb.limit), orbLimit > 0
            {
                let value = String(format: "%gh of %gh", orbLeft, orbLimit)
                add("Orb hours", remaining: value + " remaining", left: orbLeft, limit: orbLimit, factValue: value + " left")
            }
        }
        var free: String?
        if let match = text.firstMatch(of: #/Amp Free: \$(?<left>[0-9.,]+)\s*/\s*\$(?<limit>[0-9.,]+) remaining/#),
            let left = amount(match.left), let limit = amount(match.limit), limit > 0
        {
            free = String(format: "$%.2f of $%.2f left", left, limit)
        } else if let match = text.firstMatch(of: #/Amp Free: (?<left>[0-9.]+)% remaining/#), let left = amount(match.left),
            left <= 100
        {
            free = "\(Int(left.rounded()))% left today"
        }
        if plan == nil, free != nil { plan = "Free" }
        if let free { reading.facts.append(.init(label: "Amp Free", value: free)) }
        if let match = text.firstMatch(of: #/Individual credits: \$(?<left>[0-9.,]+) remaining/#), let left = amount(match.left) {
            reading.facts.append(.init(label: "Credits", value: String(format: "$%.2f left", left)))
        }
        if let plan, !plan.isEmpty, plan.count < 40, !reading.isEmpty {
            reading.facts.insert(.init(label: "Plan", value: plan), at: 0)
        }
        return reading
    }

    // MARK: Antigravity

    static func antigravityCandidates(_ paths: AgentPaths) -> [URL] {
        [
            paths.home.appendingPathComponent(".local/bin/agy"), URL(fileURLWithPath: "/opt/homebrew/bin/agy"),
            URL(fileURLWithPath: "/usr/local/bin/agy"),
        ]
    }

    /// Google asks apps not to poll Antigravity, so `agy usage --json` runs only when you press Refresh
    /// (`manual`), or once per launch while nothing is known yet. Otherwise the last reading is shown.
    static func antigravity(now: Date = Date(), manual: Bool, paths: AgentPaths = .init()) async -> AgentUsageStatus {
        let gate = AgentUsageThrottle.shared
        if !manual, let last = await gate.lastReading(.antigravity, now: now) {
            guard last.detail.isEmpty else { return last }
            return .init(
                kind: .antigravity, allowances: last.allowances, detail: "Press Refresh to update",
                checkedAt: last.checkedAt, facts: last.facts)
        }
        let status: AgentUsageStatus
        if let executable = CLIRunner.executable(antigravityCandidates(paths)) {
            status = await antigravityStatus(executable, now: now)
        } else {
            status = .unavailable(.antigravity, "Antigravity CLI (agy) not found")
        }
        await gate.record(status)
        return status
    }

    private static func antigravityStatus(_ executable: URL, now: Date) async -> AgentUsageStatus {
        guard
            let result = await CLIRunner.run(
                executable, arguments: ["usage", "--json"],
                extraEnvironment: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true", "NO_COLOR": "1"], timeout: 30)
        else { return await failed(.antigravity, reason: "Could not start the Antigravity CLI", now: now) }
        if result.timedOut { return await failed(.antigravity, reason: "Antigravity CLI did not answer in time", now: now) }
        let messages = result.errorOutput + "\n" + result.output
        if messages.contains(#"unexpected argument "usage""#) {
            return .unavailable(.antigravity, "Update the Antigravity CLI to 1.5.22 or later")
        }
        if messages.contains("Please sign in to view account usage") {
            return .unavailable(.antigravity, "Sign in with the Antigravity CLI (agy)")
        }
        guard result.status == 0 else {
            return await failed(.antigravity, reason: "Antigravity CLI could not read usage", now: now)
        }
        let reading = parseAntigravity(result.stdout, now: now)
        guard !reading.isEmpty else {
            return await failed(.antigravity, reason: "Antigravity CLI output was not recognised", now: now)
        }
        return .init(
            kind: .antigravity, allowances: reading.allowances, detail: "", checkedAt: Date(), facts: reading.facts)
    }

    /// Antigravity's buckets in display order. Unknown buckets are left out.
    static let antigravityBuckets: [(id: String, name: String)] = [
        ("gemini-5h", "Gemini 5h"), ("gemini-weekly", "Gemini weekly"), ("gemini-argon-wtu-weekly", "Argon weekly"),
        ("3p-5h", "Other 5h"), ("3p-weekly", "Other weekly"),
    ]

    /// `{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"buckets":[{"id":"gemini-5h",
    /// "window":"5h","remaining_fraction":0.5,"reset_time":"2026-12-07T01:02:03Z"}]}]}}}`. A window that
    /// hasn't started has no reset time (or the Unix epoch) and is listed as a fact.
    static func parseAntigravity(_ data: Data, now: Date) -> AgentReading {
        guard data.count <= 256_000,
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            root["status"] as? String == "SUCCESS",
            let command = root["command"] as? [String: Any], command["name"] as? String == "usage",
            let groups = (command["data"] as? [String: Any])?["groups"] as? [[String: Any]]
        else { return AgentReading() }
        var found: [String: (fraction: Double, reset: Date?)] = [:]
        for bucket in groups.flatMap({ $0["buckets"] as? [[String: Any]] ?? [] }) {
            guard let id = bucket["id"] as? String, found[id] == nil,
                antigravityBuckets.contains(where: { $0.id == id }),
                bucket["disabled"] as? Bool != true,
                let value = bucket["remaining_fraction"] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                value.doubleValue.isFinite, (0...1).contains(value.doubleValue)
            else { continue }
            let reset = (bucket["reset_time"] as? String).flatMap(isoDate).flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
            found[id] = (value.doubleValue, reset)
        }
        var reading = AgentReading()
        for (id, name) in antigravityBuckets {
            guard let (fraction, reset) = found[id] else { continue }
            let percent = fraction * 100
            if let reset {
                if let window = allowance(name: name, used: 100 - percent, reset: reset, now: now) {
                    reading.allowances.append(window)
                }
            } else {
                reading.facts.append(.init(label: name, value: "\(Int(percent.rounded()))% left · not started"))
            }
        }
        return reading
    }

    // MARK: API-key providers

    private static func keyRequest(_ address: String, key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// The end of the current UTC day, Monday-based week or month, as OpenRouter counts its limits.
    static func utcPeriodEnd(_ period: String?, now: Date) -> Date? {
        let components: [String: Calendar.Component] = ["daily": .day, "weekly": .weekOfYear, "monthly": .month]
        guard let period, let component = components[period] else { return nil }
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.dateInterval(of: component, for: now)?.end
    }

    private static func dollars(_ value: Double) -> String { String(format: "$%.2f", value) }

    // MARK: OpenRouter

    static func openRouter(now: Date = Date()) async -> AgentUsageStatus {
        guard let key = AgentKeyStore.key(for: .openRouter) else { return .unavailable(.openRouter, missingKey) }
        let gate = AgentUsageThrottle.shared
        switch await gate.admit(.openRouter, now: now) {
        case .reuse(let status): return status
        case .throttled(let retry): return await failed(.openRouter, rateLimitedUntil: retry, now: now)
        case .request: break
        }
        var isManagement = false
        var status = await send(
            keyRequest("https://openrouter.ai/api/v1/key", key: key), kind: .openRouter, now: now,
            parse: parseOpenRouterKey,
            facts: { data, now in
                isManagement = openRouterIsManagementKey(data)
                return parseOpenRouterFacts(data, now: now)
            })
        // A management key can also read the account's balance; any failure there just leaves it out.
        if isManagement, status.detail.isEmpty, let balance = await openRouterBalance(key: key) {
            status = .init(
                kind: .openRouter, allowances: status.allowances, detail: "", checkedAt: status.checkedAt,
                facts: status.facts + [balance])
        }
        if !status.waitingForNetwork { await gate.record(status) }
        return status
    }

    private static func openRouterBalance(key: String) async -> AgentFact? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 10
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: RejectUsageRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard
            let (data, response) = try? await session.data(
                for: keyRequest("https://openrouter.ai/api/v1/credits", key: key)),
            (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 64_000
        else { return nil }
        return parseOpenRouterCredits(data)
    }

    private static func openRouterKeyData(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [String: Any]
    }

    static func openRouterIsManagementKey(_ data: Data) -> Bool {
        openRouterKeyData(data)?["is_management_key"] as? Bool == true
    }

    /// One dollar limit: its allowance when it has a reset period, otherwise nil (see the facts).
    private static func openRouterDollarLimit(
        _ name: String, limit: Double?, spent: Double?, period: String?, now: Date
    ) -> (allowance: AgentAllowance?, fact: AgentFact)? {
        guard let limit, limit > 0, let spent, spent.isFinite else { return nil }
        let used = max(0, spent)
        let left = max(0, limit - used)
        let fact = AgentFact(label: name, value: "\(dollars(left)) of \(dollars(limit)) left")
        guard let reset = utcPeriodEnd(period, now: now) else { return (nil, fact) }
        return (
            .init(
                name: name, remaining: "\(dollars(left)) of \(dollars(limit)) remaining", resetsAt: reset,
                remainingPercent: min(100, left / limit * 100), spentDollars: used), fact
        )
    }

    private static func openRouterLimits(_ data: Data, now: Date) -> [(allowance: AgentAllowance?, fact: AgentFact)] {
        guard let key = openRouterKeyData(data) else { return [] }
        var limits: [(allowance: AgentAllowance?, fact: AgentFact)] = []
        if let limit = number(key["limit"]),
            let entry = openRouterDollarLimit(
                "Key limit", limit: limit, spent: number(key["limit_remaining"]).map { limit - max(0, $0) },
                period: key["limit_reset"] as? String, now: now)
        {
            limits.append(entry)
        }
        if let budget = key["effective_budget"] as? [String: Any],
            let entry = openRouterDollarLimit(
                "Budget", limit: number(budget["limit_usd"]), spent: number(budget["spend_usd"]),
                period: budget["reset_interval"] as? String, now: now)
        {
            limits.append(entry)
        }
        if let free = key["free_model_daily_requests"] as? [String: Any], let limit = number(free["limit"]), limit > 0,
            let used = number(free["used"]), used.isFinite, let reset = utcPeriodEnd("daily", now: now)
        {
            let left = max(0, limit - max(0, used))
            let allowance = AgentAllowance(
                name: "Free requests", remaining: "\(Int(left)) of \(Int(limit)) remaining", resetsAt: reset,
                remainingPercent: min(100, left / limit * 100))
            limits.append((allowance, AgentFact(label: "Free requests", value: "\(Int(left)) of \(Int(limit)) left")))
        }
        return limits
    }

    /// `GET /api/v1/key`: the key's own limit, the budget it is checked against, and free-model requests.
    static func parseOpenRouterKey(_ data: Data, now: Date) -> [AgentAllowance] {
        openRouterLimits(data, now: now).compactMap(\.allowance)
    }

    /// The plan, limits that never reset, and what the key spent today, this week and this month.
    static func parseOpenRouterFacts(_ data: Data, now: Date) -> [AgentFact] {
        guard let key = openRouterKeyData(data) else { return [] }
        var facts: [AgentFact] = []
        if let free = key["is_free_tier"] as? Bool { facts.append(.init(label: "Plan", value: free ? "Free" : "Pay-as-you-go")) }
        facts += openRouterLimits(data, now: now).filter { $0.allowance == nil }.map(\.fact)
        // A management key can't run requests, so its own spend is always zero.
        if key["is_management_key"] as? Bool != true {
            for (field, label) in [
                ("usage_daily", "Spent today"), ("usage_weekly", "Spent this week"), ("usage_monthly", "Spent this month"),
            ] {
                if let spent = number(key[field]), spent.isFinite {
                    facts.append(.init(label: label, value: dollars(max(0, spent))))
                }
            }
        }
        return facts
    }

    /// `GET /api/v1/credits`: credits bought minus credits used.
    static func parseOpenRouterCredits(_ data: Data) -> AgentFact? {
        guard let credits = openRouterKeyData(data), let total = number(credits["total_credits"]),
            let used = number(credits["total_usage"]), total.isFinite, used.isFinite
        else { return nil }
        return .init(label: "Balance", value: dollars(max(0, max(0, total) - max(0, used))))
    }

    // MARK: Z.ai

    static func zai(now: Date = Date()) async -> AgentUsageStatus {
        guard let key = AgentKeyStore.key(for: .zai) else { return .unavailable(.zai, missingKey) }
        return await fetch(
            keyRequest("https://api.z.ai/api/monitor/usage/quota/limit", key: key), kind: .zai, now: now,
            parse: { data, now in parseZaiQuota(data, now: now).allowances },
            facts: { data, now in parseZaiQuota(data, now: now).facts }, explain: explainZai)
    }

    /// Z.ai answers some errors with HTTP 200 and `success: false`.
    static func explainZai(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], root["success"] as? Bool == false
        else { return nil }
        if (root["msg"] as? String)?.localizedCaseInsensitiveContains("coding plan") == true {
            return "No active GLM Coding Plan for this key"
        }
        if number(root["code"]) == 401 { return rejectedKey }
        return nil
    }

    /// `limits[]`: token windows (`unit` 3 = hour, 4 = day, 6 = week, 5 = month, times `number`) with the
    /// share used as `percentage`, and web searches (`TIME_LIMIT`) as `currentValue` of `usage`. Resets are
    /// epoch milliseconds.
    static func parseZaiQuota(_ data: Data, now: Date) -> AgentReading {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            root["success"] as? Bool != false,
            let limits = ((root["data"] as? [String: Any]) ?? root)["limits"] as? [[String: Any]]
        else { return AgentReading() }
        let units: [Double: Double] = [3: 3_600, 4: 86_400, 6: 604_800, 5: 30 * 86_400]
        var reading = AgentReading()
        func uniqueName(_ name: String) -> String {
            let taken = Set(reading.allowances.map(\.name) + reading.facts.map(\.label))
            return taken.contains(name) ? "Secondary \(name.lowercased())" : name
        }
        for entry in limits {
            let type = (entry["type"] as? String) ?? (entry["name"] as? String)
            let reset = AgentLocalTokens.date(entry["nextResetTime"])
            if type == "CREDIT_LIMIT" || type == "TOKENS_LIMIT" {
                guard let unit = number(entry["unit"]).flatMap({ units[$0] }), let count = number(entry["number"]), count > 0,
                    let used = number(entry["percentage"]), used.isFinite
                else { continue }
                let clamped = min(100, max(0, used))
                let name = uniqueName(windowTitle(seconds: unit * count) ?? "Quota")
                if let reset {
                    if let window = allowance(name: name, used: clamped, reset: reset, now: now) {
                        reading.allowances.append(window)
                    }
                } else {
                    reading.facts.append(.init(label: name, value: "\(Int((100 - clamped).rounded()))% left"))
                }
            } else if type == "TIME_LIMIT" {
                guard let used = number(entry["currentValue"]), let limit = number(entry["usage"]), used >= 0, limit > 0
                else { continue }
                let left = max(0, limit - used)
                let name = uniqueName("Web searches")
                if let reset, reset > now, reset < now.addingTimeInterval(35 * 86_400) {
                    reading.allowances.append(
                        .init(
                            name: name, remaining: "\(Int(left)) of \(Int(limit)) remaining", resetsAt: reset,
                            remainingPercent: min(100, left / limit * 100)))
                } else {
                    reading.facts.append(.init(label: name, value: "\(Int(left)) of \(Int(limit)) left"))
                }
            }
        }
        return reading
    }

    // MARK: Ollama

    static func ollama(now: Date = Date()) async -> AgentUsageStatus {
        guard let key = AgentKeyStore.key(for: .ollama) else { return .unavailable(.ollama, missingKey) }
        return await fetch(
            keyRequest("https://ollama.com/api/balance", key: key), kind: .ollama, now: now,
            parse: { data, now in parseOllamaBalance(data, now: now).allowances },
            facts: { data, now in parseOllamaBalance(data, now: now).facts })
    }

    /// `{"included":{"session":{"remaining_percent":80,"resets_at":"…"},"weekly":{…},"allowance_usd":100,
    /// "balance_usd":72.5,"period":{"from":"…","until":"…"}},"purchased":{"balance_usd":5}}`.
    static func parseOllamaBalance(_ data: Data, now: Date) -> AgentReading {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let included = root["included"] as? [String: Any]
        else { return AgentReading() }
        var reading = AgentReading()
        for (key, name) in [("session", "5-hour"), ("weekly", "Weekly")] {
            guard let entry = included[key] as? [String: Any], let left = number(entry["remaining_percent"]), left.isFinite
            else { continue }
            let clamped = min(100, max(0, left))
            if let reset = AgentLocalTokens.date(entry["resets_at"]) {
                if let window = allowance(name: name, used: 100 - clamped, reset: reset, now: now) {
                    reading.allowances.append(window)
                }
            } else {
                reading.facts.append(.init(label: name, value: "\(Int(clamped.rounded()))% left"))
            }
        }
        if let limit = number(included["allowance_usd"]), limit > 0, let balance = number(included["balance_usd"]),
            balance.isFinite
        {
            let left = min(limit, max(0, balance))
            let until = AgentLocalTokens.date((included["period"] as? [String: Any])?["until"])
            if let until, until > now, until < now.addingTimeInterval(35 * 86_400) {
                reading.allowances.append(
                    .init(
                        name: "Monthly", remaining: "\(dollars(left)) of \(dollars(limit)) remaining", resetsAt: until,
                        remainingPercent: left / limit * 100, spentDollars: limit - left))
            } else {
                reading.facts.append(.init(label: "Monthly", value: "\(dollars(left)) of \(dollars(limit)) left"))
            }
        }
        if let purchased = root["purchased"] as? [String: Any], let balance = number(purchased["balance_usd"]),
            balance.isFinite
        {
            reading.facts.append(.init(label: "Credits", value: dollars(max(0, balance))))
        }
        return reading
    }
}
