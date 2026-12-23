import Foundation
import Testing

@testable import AAYRA

/// Amp, Antigravity, OpenRouter, Z.ai and Ollama, from the response shapes each provider documents.
struct AgentProviderParsingTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)  // 2027-01-15 08:00 UTC

    private func iso(_ offset: TimeInterval) -> String {
        ISO8601DateFormatter().string(from: now.addingTimeInterval(offset))
    }

    private func json(_ text: String) -> Data { Data(text.utf8) }

    // MARK: Amp

    @Test func ampTierShowsAgentUsageAndOrbHoursUntilThePeriodEnds() throws {
        let text = """
            Signed in as someone@example.com (someone)
            Amp Megawatt Tier: agent usage $19.98 of $20.00 remaining (100%), orb usage 737.6h of 750h a1.small orb hours remaining (98%) - period 2027-01-01 to 2027-02-01, ends in 17 days
            Individual credits: $57.45 remaining (set up auto-reload to avoid running out) - https://ampcode.com/settings
            """
        let reading = AgentAccountUsage.parseAmp(text, now: now)
        #expect(reading.allowances.map(\.name) == ["Agent usage", "Orb hours"])
        let agent = try #require(reading.allowances.first)
        #expect(agent.remaining == "$19.98 of $20.00 remaining")
        #expect(abs((agent.remainingPercent ?? 0) - 99.9) < 0.01)
        #expect(abs((agent.spentDollars ?? 0) - 0.02) < 0.001)
        #expect(agent.resetsAtIsDateOnly)
        let components = Calendar.current.dateComponents([.year, .month, .day], from: agent.resetsAt)
        #expect(components == DateComponents(year: 2027, month: 2, day: 1))
        #expect(reading.allowances[1].remaining == "737.6h of 750h remaining")
        #expect(reading.facts == [.init(label: "Plan", value: "Megawatt"), .init(label: "Credits", value: "$57.45 left")])
        // The signed-in address is never kept.
        #expect(!"\(reading)".contains("example.com"))
    }

    @Test func ampFreeAccountsReportTheirDailyShare() {
        let percent = AgentAccountUsage.parseAmp(
            "Amp Free: 61% remaining today (resets daily) - https://ampcode.com/settings#amp-free", now: now)
        #expect(percent.allowances.isEmpty)
        #expect(percent.facts == [.init(label: "Plan", value: "Free"), .init(label: "Amp Free", value: "61% left today")])
        let dollars = AgentAccountUsage.parseAmp("Amp Free: $7.50/$10.00 remaining (replenishes +$0.42/hour)", now: now)
        #expect(dollars.facts.last == .init(label: "Amp Free", value: "$7.50 of $10.00 left"))
    }

    @Test func ampStripsColoursAndBoldMarkers() {
        let text = "\u{1B}[1mAmp **Pro** Tier\u{1B}[0m: agent usage $5.00 of $10.00 remaining - period 2027-01-01 to 2027-02-01"
        let reading = AgentAccountUsage.parseAmp(text, now: now)
        #expect(reading.allowances.first?.remainingPercent == 50)
        #expect(reading.facts.first == .init(label: "Plan", value: "Pro"))
    }

    @Test func ampWithoutAPeriodKeepsTheBalanceAsAFact() {
        let reading = AgentAccountUsage.parseAmp("Amp Pro Tier: agent usage $5.00 of $10.00 remaining", now: now)
        #expect(reading.allowances.isEmpty)
        #expect(reading.facts.contains(.init(label: "Agent usage", value: "$5.00 of $10.00 left")))
    }

    @Test func ampIgnoresUnrelatedOutput() {
        #expect(AgentAccountUsage.parseAmp("Error: not logged in", now: now).isEmpty)
        #expect(AgentAccountUsage.parseAmp("Signed in as someone@example.com", now: now).isEmpty)
    }

    // MARK: Antigravity

    private func antigravity(_ buckets: String, status: String = "SUCCESS", name: String = "usage") -> Data {
        json(#"{"status":"\#(status)","command":{"name":"\#(name)","data":{"groups":[{"buckets":[\#(buckets)]}]}}}"#)
    }

    @Test func antigravityListsWindowsInOrderAndUnstartedOnesAsFacts() {
        let data = json(
            """
            {"status":"SUCCESS","command":{"name":"usage","data":{"description":"Usage","groups":[
              {"name":"Claude and GPT models","buckets":[
                {"id":"3p-weekly","window":"weekly","remaining_fraction":0.25,"reset_time":"\(iso(3 * 86_400))"},
                {"id":"3p-5h","window":"5h","remaining_fraction":0.5,"reset_time":"\(iso(3_600))"}
              ]},
              {"name":"Gemini Models","buckets":[
                {"id":"gemini-weekly","window":"weekly","remaining_fraction":0},
                {"id":"gemini-5h","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}
              ]}
            ]}}}
            """)
        let reading = AgentAccountUsage.parseAntigravity(data, now: now)
        #expect(reading.allowances.map(\.name) == ["Other 5h", "Other weekly"])
        #expect(reading.allowances.map(\.remainingPercent) == [50, 25])
        #expect(
            reading.facts == [
                .init(label: "Gemini 5h", value: "100% left · not started"),
                .init(label: "Gemini weekly", value: "0% left · not started"),
            ])
    }

    @Test func antigravitySkipsUnknownDisabledDuplicateAndInvalidBuckets() {
        let reset = iso(3_600)
        let data = antigravity(
            """
            {"id":"future-bucket","window":"5h","remaining_fraction":0.5,"reset_time":"\(reset)"},
            {"id":"gemini-5h","window":"5h","remaining_fraction":0.4,"reset_time":"\(reset)","disabled":true},
            {"id":"3p-5h","window":"5h","remaining_fraction":0.3,"reset_time":"\(reset)"},
            {"id":"3p-5h","window":"5h","remaining_fraction":0.9,"reset_time":"\(reset)"},
            {"id":"3p-weekly","window":"weekly","remaining_fraction":1.5,"reset_time":"\(reset)"}
            """)
        let reading = AgentAccountUsage.parseAntigravity(data, now: now)
        #expect(reading.allowances.map(\.name) == ["Other 5h"])
        #expect(abs((reading.allowances.first?.remainingPercent ?? 0) - 30) < 0.001)
        #expect(reading.facts.isEmpty)
    }

    @Test func antigravityRejectsFailedOrOtherCommands() {
        let bucket = #"{"id":"3p-5h","window":"5h","remaining_fraction":0.5}"#
        #expect(AgentAccountUsage.parseAntigravity(antigravity(bucket, status: "ERROR"), now: now).isEmpty)
        #expect(AgentAccountUsage.parseAntigravity(antigravity(bucket, name: "login"), now: now).isEmpty)
        #expect(AgentAccountUsage.parseAntigravity(json("not json"), now: now).isEmpty)
    }

    @Test func antigravityIsOnlyReadOnRefreshSoItsAgeIsNeverStale() async {
        #expect(AgentUsageThrottle.staleAfter(for: .antigravity) == .infinity)
        let gate = AgentUsageThrottle()
        #expect(await gate.lastReading(.antigravity, now: now) == nil)
        let status = AgentUsageStatus(kind: .antigravity, allowances: [], detail: "", checkedAt: now, facts: [])
        await gate.record(status)
        #expect(await gate.lastReading(.antigravity, now: now) == status)
        await gate.forget(.antigravity)
        #expect(await gate.lastReading(.antigravity, now: now) == nil)
    }

    // MARK: OpenRouter

    @Test func openRouterKeyLimitBudgetAndFreeRequestsResetOnUTCPeriods() throws {
        let data = json(
            """
            {"data":{"is_management_key":false,"is_free_tier":false,"limit":10,"limit_remaining":7.5,"limit_reset":"daily",
             "effective_budget":{"limit_usd":50,"spend_usd":12.5,"reset_interval":"monthly"},
             "free_model_daily_requests":{"limit":200,"used":20},
             "usage_daily":2.5,"usage_weekly":10,"usage_monthly":12.5}}
            """)
        let allowances = AgentAccountUsage.parseOpenRouterKey(data, now: now)
        #expect(allowances.map(\.name) == ["Key limit", "Budget", "Free requests"])
        let key = try #require(allowances.first)
        #expect(key.remaining == "$7.50 of $10.00 remaining")
        #expect(key.remainingPercent == 75)
        #expect(key.spentDollars == 2.5)
        #expect(key.resetsAt == ISO8601DateFormatter().date(from: "2027-01-16T00:00:00Z"))
        #expect(allowances[1].resetsAt == ISO8601DateFormatter().date(from: "2027-02-01T00:00:00Z"))
        #expect(allowances[2].remaining == "180 of 200 remaining")
        #expect(
            AgentAccountUsage.parseOpenRouterFacts(data, now: now) == [
                .init(label: "Plan", value: "Pay-as-you-go"), .init(label: "Spent today", value: "$2.50"),
                .init(label: "Spent this week", value: "$10.00"), .init(label: "Spent this month", value: "$12.50"),
            ])
    }

    @Test func openRouterWeeklyLimitsResetOnMonday() {
        // 2027-01-15 is a Friday; the week ends at Monday 2027-01-18 00:00 UTC.
        #expect(AgentAccountUsage.utcPeriodEnd("weekly", now: now) == ISO8601DateFormatter().date(from: "2027-01-18T00:00:00Z"))
        #expect(AgentAccountUsage.utcPeriodEnd(nil, now: now) == nil)
        #expect(AgentAccountUsage.utcPeriodEnd("yearly", now: now) == nil)
    }

    @Test func openRouterLimitWithoutResetIsAFact() {
        let data = json(
            #"{"data":{"is_management_key":false,"is_free_tier":true,"limit":5,"limit_remaining":1,"limit_reset":null}}"#)
        #expect(AgentAccountUsage.parseOpenRouterKey(data, now: now).isEmpty)
        #expect(
            AgentAccountUsage.parseOpenRouterFacts(data, now: now) == [
                .init(label: "Plan", value: "Free"), .init(label: "Key limit", value: "$1.00 of $5.00 left"),
            ])
    }

    @Test func openRouterManagementKeysShowTheAccountBalanceNotTheirOwnSpend() {
        let key = json(
            #"{"data":{"is_management_key":true,"is_free_tier":false,"usage_daily":0,"usage_weekly":0,"usage_monthly":0}}"#)
        #expect(AgentAccountUsage.openRouterIsManagementKey(key))
        #expect(AgentAccountUsage.parseOpenRouterFacts(key, now: now) == [.init(label: "Plan", value: "Pay-as-you-go")])
        let credits = json(#"{"data":{"total_credits":100,"total_usage":42.5}}"#)
        #expect(AgentAccountUsage.parseOpenRouterCredits(credits) == .init(label: "Balance", value: "$57.50"))
    }

    // MARK: Z.ai

    @Test func zaiTokenWindowsUseMillisecondResetsAndWebSearchesCount() {
        let hour = Int64((now.timeIntervalSince1970 + 3_600) * 1_000)
        let week = Int64((now.timeIntervalSince1970 + 5 * 86_400) * 1_000)
        let data = json(
            """
            {"code":200,"success":true,"data":{"limits":[
              {"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":40,"nextResetTime":\(hour)},
              {"type":"TOKENS_LIMIT","unit":6,"number":1,"percentage":10,"nextResetTime":\(week)},
              {"type":"TIME_LIMIT","unit":5,"number":1,"usage":100,"currentValue":25,"nextResetTime":\(week)}
            ]}}
            """)
        let reading = AgentAccountUsage.parseZaiQuota(data, now: now)
        #expect(reading.allowances.map(\.name) == ["5-hour", "Weekly", "Web searches"])
        #expect(reading.allowances.map(\.remainingPercent) == [60, 90, 75])
        #expect(reading.allowances[0].resetsAt == Date(timeIntervalSince1970: Double(hour) / 1_000))
        #expect(reading.allowances[2].remaining == "75 of 100 remaining")
        #expect(reading.facts.isEmpty)
    }

    @Test func zaiWindowWithoutResetIsAFact() {
        let data = json(#"{"success":true,"data":{"limits":[{"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":0}]}}"#)
        let reading = AgentAccountUsage.parseZaiQuota(data, now: now)
        #expect(reading.allowances.isEmpty)
        #expect(reading.facts == [.init(label: "5-hour", value: "100% left")])
    }

    @Test func zaiExplainsErrorsSentWithHTTP200() {
        let plan = json(#"{"code":500,"success":false,"msg":"No active coding plan found"}"#)
        #expect(AgentAccountUsage.parseZaiQuota(plan, now: now).isEmpty)
        #expect(AgentAccountUsage.explainZai(plan) == "No active GLM Coding Plan for this key")
        #expect(
            AgentAccountUsage.explainZai(json(#"{"code":401,"success":false,"msg":"token expired"}"#))
                == AgentAccountUsage.rejectedKey)
        #expect(AgentAccountUsage.explainZai(json(#"{"success":true,"data":{"limits":[]}}"#)) == nil)
    }

    // MARK: Ollama

    @Test func ollamaSessionWeeklyAndMonthlyAllowances() throws {
        let data = json(
            """
            {"included":{"session":{"remaining_percent":80,"resets_at":"\(iso(3_600))"},
             "weekly":{"remaining_percent":55.5,"resets_at":"\(iso(4 * 86_400))"},
             "allowance_usd":100,"balance_usd":72.5,"period":{"from":"\(iso(-10 * 86_400))","until":"\(iso(20 * 86_400))"}},
             "purchased":{"balance_usd":5}}
            """)
        let reading = AgentAccountUsage.parseOllamaBalance(data, now: now)
        #expect(reading.allowances.map(\.name) == ["5-hour", "Weekly", "Monthly"])
        #expect(reading.allowances.map(\.remainingPercent) == [80, 55.5, 72.5])
        let monthly = try #require(reading.allowances.last)
        #expect(monthly.spentDollars == 27.5)
        #expect(monthly.remaining == "$72.50 of $100.00 remaining")
        #expect(reading.facts == [.init(label: "Credits", value: "$5.00")])
    }

    @Test func ollamaFreeAccountHasOnlyItsCredits() {
        let data = json(
            #"{"included":{"balance_usd":0,"allowance_usd":0,"period":{"from":"2027-01-01T00:00:00Z","until":"2027-02-01T00:00:00Z"}},"purchased":{"balance_usd":0}}"#
        )
        let reading = AgentAccountUsage.parseOllamaBalance(data, now: now)
        #expect(reading.allowances.isEmpty)
        #expect(reading.facts == [.init(label: "Credits", value: "$0.00")])
        #expect(AgentAccountUsage.parseOllamaBalance(json("{}"), now: now).isEmpty)
    }

    // MARK: Keys, detection and the CLI runner

    @Test func pastedKeysAreTrimmedAndValidated() {
        #expect(AgentKeyStore.normalized("  sk-or-v1-abc123\n") == "sk-or-v1-abc123")
        #expect(AgentKeyStore.normalized("") == nil)
        #expect(AgentKeyStore.normalized("   ") == nil)
        #expect(AgentKeyStore.normalized("two words") == nil)
        #expect(AgentKeyStore.normalized("ключ") == nil)
        #expect(AgentKeyStore.normalized(String(repeating: "a", count: 512)) != nil)
        #expect(AgentKeyStore.normalized(String(repeating: "a", count: 513)) == nil)
    }

    @Test func apiKeyAgentsAreFoundOnlyWhenAKeyIsSaved() {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("aayra-keys-\(UUID().uuidString)")
        let paths = AgentPaths(home: home, environment: [:])
        #expect(AgentTool.detectedOnThisMac(paths, hasKey: { _ in false }).isDisjoint(with: [.openRouter, .zai, .ollama]))
        let found = AgentTool.detectedOnThisMac(paths, hasKey: { $0 == .zai })
        #expect(found.contains(.zai))
        #expect(!found.contains(.openRouter))
        #expect(!AgentUsageStatus.Kind.claude.usesAPIKey)
        #expect(AgentUsageStatus.Kind.allCases.filter(\.usesAPIKey) == [.openRouter, .zai, .ollama])
    }

    @Test func newAgentsAreAccountOnlyAndKeepExistingDefaults() throws {
        let added: [AgentTool] = [.amp, .antigravity, .openRouter, .zai, .ollama]
        #expect(Array(AgentTool.allCases.suffix(5)) == added)
        let zcode = try #require(AgentTool.allCases.firstIndex(of: .zcode))
        #expect(AgentTool.allCases[zcode + 1] == .deepSeek)
        for tool in added {
            #expect(tool.account != nil)
            #expect(!tool.keepsLocalTokens)
            #expect(tool.menuBarPercentageMeaning == .remaining)
        }
        #expect(
            AgentUsageStatus.Kind.allCases.map(\.slug) == [
                "claude", "codex", "copilot", "opencode", "gemini", "amp", "antigravity", "openrouter", "zai", "ollama",
            ])
    }

    @Test func cliRunnerCapturesOutputAndExitStatus() async throws {
        let echo = try #require(await CLIRunner.run(URL(fileURLWithPath: "/bin/echo"), arguments: ["hello"], timeout: 5))
        #expect(echo.status == 0)
        #expect(echo.output == "hello\n")
        #expect(!echo.timedOut)
        let shell = try #require(
            await CLIRunner.run(
                URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "echo \"$AAYRA_TEST\" >&2; exit 3"],
                extraEnvironment: ["AAYRA_TEST": "oops"], timeout: 5))
        #expect(shell.status == 3)
        #expect(shell.errorOutput == "oops\n")
    }

    @Test func cliRunnerKillsAToolThatDoesNotFinish() async throws {
        let started = Date()
        let result = try #require(await CLIRunner.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"], timeout: 0.3))
        #expect(result.timedOut)
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(await CLIRunner.run(URL(fileURLWithPath: "/nonexistent/tool"), arguments: [], timeout: 1) == nil)
    }

    @Test func cliRunnerCapsOutput() async throws {
        let result = try #require(
            await CLIRunner.run(
                URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "head -c 100000 /dev/zero"], timeout: 5, maxBytes: 1_000))
        #expect(result.stdout.count == 1_000)
        #expect(result.status == 0)
    }

    @Test func cliSearchPathStartsWithTheToolsOwnFolder() {
        let path = CLIRunner.searchPath(for: URL(fileURLWithPath: "/Users/me/.local/bin/amp"))
        #expect(path == "/Users/me/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")
        #expect(
            CLIRunner.searchPath(for: URL(fileURLWithPath: "/opt/homebrew/bin/amp")).hasPrefix("/opt/homebrew/bin:/usr/local"))
    }
}
