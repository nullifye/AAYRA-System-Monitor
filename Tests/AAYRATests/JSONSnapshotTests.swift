import Foundation
import Testing

@testable import AAYRA

struct JSONSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func argumentsSelectSectionsAndRejectUnknownOnes() {
        #expect(JSONSnapshot.parse([]) == .sections([.system, .agents]))
        #expect(JSONSnapshot.parse(["agents"]) == .sections([.agents]))
        #expect(JSONSnapshot.parse(["system", "agents", "system"]) == .sections([.system, .agents]))
        #expect(JSONSnapshot.parse(["agents", "--help"]) == .help)
        #expect(JSONSnapshot.parse(["-h"]) == .help)
        #expect(JSONSnapshot.parse(["Agents"]) == nil)
        #expect(JSONSnapshot.parse(["--force"]) == nil)
    }

    /// The same shape `AgentUsageThrottle` saves, written by hand so the test pins the stored format.
    private func savedCache(checkedAt: Date) -> Data {
        func date(_ offset: TimeInterval) -> Double { now.addingTimeInterval(offset).timeIntervalSinceReferenceDate }
        let json = """
            {"nextAttempt":{},"consecutiveFailures":{},"lastAttempt":{},
             "lastGood":{
               "Claude":[
                 {"name":"5-hour","remaining":"52% remaining","resetsAt":\(date(3_600)),"remainingPercent":51.54},
                 {"name":"Old","remaining":"10% remaining","resetsAt":\(date(-60)),"remainingPercent":10}],
               "OpenCode":[
                 {"name":"Monthly","remaining":"$0.00 of $50.00 remaining","resetsAt":\(date(86_400)),
                  "remainingPercent":0,"spentDollars":55.5}],
               "Gemini CLI":[
                 {"name":"Daily","remaining":"10% remaining","resetsAt":\(date(-1)),"remainingPercent":10}]},
             "lastGoodAt":{"Claude":\(checkedAt.timeIntervalSinceReferenceDate)},
             "lastGoodFacts":{"Claude":[{"label":"Plan","value":"Max"}]}}
            """
        return Data(json.utf8)
    }

    @Test func savedAllowancesDropResetWindowsAndProvidersWithNothingLeft() {
        let statuses = AgentUsageThrottle.savedStatuses(from: savedCache(checkedAt: now), now: now)
        #expect(statuses.map(\.kind) == [.claude, .openCode])
        #expect(statuses.first?.allowances.map(\.name) == ["5-hour"])
        #expect(statuses.first?.facts == [AgentFact(label: "Plan", value: "Max")])
        #expect(AgentUsageThrottle.savedStatuses(from: nil, now: now).isEmpty)
        #expect(AgentUsageThrottle.savedStatuses(from: Data("not json".utf8), now: now).isEmpty)
    }

    @Test func agentsUseStableKeysAndRoundedPercentagesThatAddUp() throws {
        let statuses = AgentUsageThrottle.savedStatuses(from: savedCache(checkedAt: now.addingTimeInterval(-120)), now: now)
        let agents = JSONSnapshot.agents(statuses, now: now)
        #expect(Set(agents.keys) == ["claude", "opencode"])
        let claude = try #require(agents["claude"])
        #expect(claude.ageSeconds == 120)
        #expect(claude.stale == false)
        #expect(claude.allowances.first?.remainingPercent == 51.5)
        #expect(claude.allowances.first?.usedPercent == 48.5)
        let openCode = try #require(agents["opencode"])
        #expect(openCode.stale == true)  // never marked with a check time
        #expect(openCode.ageSeconds == nil)
        #expect(openCode.allowances.first?.spentDollars == 55.5)
        #expect(openCode.facts == nil)
    }

    @Test func oldReadingsAreStale() {
        let statuses = AgentUsageThrottle.savedStatuses(from: savedCache(checkedAt: now.addingTimeInterval(-601)), now: now)
        #expect(JSONSnapshot.agents(statuses, now: now)["claude"]?.stale == true)
    }

    @Test func outputNamesItsSchemaAndLeavesOutMissingValues() {
        let snapshot = JSONSnapshot.Snapshot(
            generatedAt: now, appVersion: nil, system: nil,
            agents: ["claude": .init(name: "Claude", checkedAt: nil, ageSeconds: nil, stale: true, allowances: [], facts: nil)])
        let text = JSONSnapshot.encode(snapshot)
        #expect(text.contains(#""schema" : "aayra.snapshot.v1""#))
        #expect(text.contains(#""generatedAt" : "2027-01-15T08:00:00Z""#))
        #expect(!text.contains("appVersion"))
        #expect(!text.contains("system"))
        #expect(!text.contains("checkedAt"))
        #expect(!text.contains("null"))
    }

    @Test func percentKeepsOneDecimal() {
        #expect(JSONSnapshot.percent(0.12345) == 12.3)
        #expect(JSONSnapshot.percent(1) == 100)
        #expect(JSONSnapshot.percent(0) == 0)
    }
}
