import Foundation
import Testing

@testable import AAYRA

/// DeepSeek Harness session logs: JSONL events, normally zstd-compressed, one `assistant/message` per reply.
struct DeepSeekHarnessTests {
    /// Real time: file discovery compares modification dates with today.
    private let now = Date()
    private var ms: Int { Int(now.timeIntervalSince1970 * 1_000) }
    private var yesterdayMs: Int { Int(Calendar.current.startOfDay(for: now).timeIntervalSince1970 * 1_000) - 60_000 }

    private func makeHome() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("aayra-dsh-\(UUID().uuidString)")
    }

    private func write(_ lines: [String], to file: URL, compressed: Bool) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = Data((lines.joined(separator: "\n") + "\n").utf8)
        try (compressed ? ZstdTests.rawFrame(text) : text).write(to: file)
    }

    private func session(cwd: String = "/Users/me/work", seeded: Bool = false) -> String {
        #"{"type":"session","version":4,"id":"s","createdAt":\#(ms),"cwd":"\#(cwd)","isSeeded":\#(seeded),"delegationDepth":0}"#
    }

    /// A reply; its usage also appears in a stream chunk, which must not be counted again.
    private func reply(id: String, input: Int, output: Int, cacheRead: Int, time: Int? = nil) -> String {
        let usage =
            #"{"inputTokens":\#(input),"outputTokens":\#(output),"cacheReadTokens":\#(cacheRead),"cacheWriteTokens":0,"totalTokens":\#(input + output + cacheRead)}"#
        return
            #"{"type":"assistant/message","seq":9,"time":\#(time ?? ms),"data":{"turn":1,"step":1,"message":{"role":"assistant","content":[{"type":"text","text":"hi"}],"source":{"kind":"llm","provider":"deepseek-account","model":"deepseek-flash"},"id":"\#(id)"},"usage":\#(usage),"stream":[{"type":"chunk","time":\#(ms),"chunk":{"type":"done","usage":\#(usage)}}]},"surfaceOp":"append"}"#
    }

    private func context(window: Int) -> String {
        #"{"type":"request/context","seq":5,"time":\#(ms),"data":{"provider":"deepseek-account","model":"deepseek-flash","contextWindow":\#(window)}}"#
    }

    @Test func todaysRepliesCountOnceAcrossCompressedAndForkedLogs() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = AgentPaths(home: home, environment: [:])
        let sessions = paths.dsh.appendingPathComponent("sessions/--Users-me-work--", isDirectory: true)
        try write(
            [
                session(),
                #"{"type":"user/message","seq":1,"time":\#(ms),"data":{"content":[{"type":"text","text":"secret prompt"}]}}"#,
                reply(id: "m1", input: 15_045, output: 240, cacheRead: 0),
                reply(id: "m2", input: 2_835, output: 191, cacheRead: 15_232),
                reply(id: "old", input: 999, output: 999, cacheRead: 999, time: yesterdayMs),
            ], to: sessions.appendingPathComponent("session-a/session.v4.jsonl.zstd"), compressed: true)
        // A fork replays its parent's replies before `session/end-seed`, then adds its own.
        try write(
            [
                session(seeded: true),
                reply(id: "m1", input: 15_045, output: 240, cacheRead: 0),
                reply(id: "copied-without-id-match", input: 7, output: 7, cacheRead: 7),
                #"{"type":"session/end-seed","seq":3,"time":\#(ms),"data":{}}"#,
                reply(id: "m3", input: 100, output: 50, cacheRead: 1_000),
            ], to: sessions.appendingPathComponent("session-b/session.v4.jsonl"), compressed: false)
        // Only session logs are read, never other files in the folder.
        try write(
            [reply(id: "x", input: 5, output: 5, cacheRead: 5)], to: sessions.appendingPathComponent("session-a/notes.jsonl"),
            compressed: false)

        let usage = try #require(AgentLocalTokens.today(for: [.deepSeek], now: now, paths: paths)[.deepSeek])
        #expect(usage.tally.input == 15_045 + 2_835 + 100)
        #expect(usage.tally.output == 240 + 191 + 50)
        #expect(usage.tally.cacheRead == 15_232 + 1_000)
        #expect(usage.total == 15_285 + 18_258 + 1_150)
        #expect(Array(usage.byModel.keys) == ["deepseek-flash"])
        #expect(usage.byProject == ["/Users/me/work": usage.total])
    }

    @Test func contextFillComesFromTheLatestReplyAndResetsAfterCompaction() throws {
        let log = Data(
            [
                session(), context(window: 1_048_576),
                reply(id: "m1", input: 1_000, output: 500, cacheRead: 50_000),
            ].joined(separator: "\n").utf8)
        let reading = try #require(DeepSeekHarness.context(log, observedAt: now))
        #expect(reading.used == 51_500)
        #expect(reading.capacity == 1_048_576)
        #expect(reading.model == "deepseek-flash")
        #expect(abs((reading.percent ?? 0) - 51_500.0 / 1_048_576 * 100) < 0.0001)

        let compacted = log + Data(("\n" + #"{"type":"compaction/end","seq":20,"time":\#(ms),"data":{}}"#).utf8)
        #expect(DeepSeekHarness.context(compacted, observedAt: now) == nil)
    }

    @Test func isFoundByItsSessionsFolderHonouringDSHHome() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let moved = home.appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(
            at: moved.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        #expect(!AgentTool.detectedOnThisMac(AgentPaths(home: home, environment: [:])).contains(.deepSeek))
        let paths = AgentPaths(home: home, environment: ["DSH_HOME": moved.path])
        #expect(AgentTool.detectedOnThisMac(paths).contains(.deepSeek))
    }

    @Test func anUnreadableLogMakesTheDayUnknownRatherThanUndercounted() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = AgentPaths(home: home, environment: [:])
        let file = paths.dsh.appendingPathComponent("sessions/w/session-c/session.v4.jsonl.zstd")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not zstd at all".utf8).write(to: file)
        #expect(DeepSeekHarness.log(file) == nil)
        #expect(AgentLocalTokens.today(for: [.deepSeek], now: now, paths: paths)[.deepSeek] == nil)
    }
}
