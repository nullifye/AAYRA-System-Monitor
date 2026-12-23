import Foundation
import Testing

@testable import AAYRA

/// Claude Desktop's Cowork sessions, which write each response to `audit.jsonl` and to a transcript.
struct ClaudeCoworkTests {
    /// Real time: file discovery compares modification dates with today.
    private let now = Date()
    private var stamp: String { ISO8601DateFormatter().string(from: now) }
    private var yesterday: String {
        ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: now).addingTimeInterval(-60))
    }

    private func makeHome() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("aayra-cowork-\(UUID().uuidString)")
    }

    private func write(_ lines: [String], to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private func assistant(
        id: String, output: Int, timestampKey: String = "timestamp", request: String? = "req-1", requestKey: String
    ) -> String {
        let requestField = request.map { #","\#(requestKey)":"\#($0)""# } ?? ""
        return
            #"{"type":"assistant","\#(timestampKey)":"\#(stamp)"\#(requestField),"cwd":"/sessions/sandbox","message":{"id":"\#(id)","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":\#(output),"cache_read_input_tokens":1000,"cache_creation_input_tokens":50}}}"#
    }

    @Test func coworkResponsesCountOnceWithTheTranscriptsFinalOutput() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = AgentPaths(home: home, environment: [:])
        let session = paths.claudeDesktopSessions[0].appendingPathComponent("account/org/local_abc", isDirectory: true)
        try write(
            [
                #"{"type":"user","timestamp":"\#(stamp)","message":{"content":"hello"}}"#,
                // The audit copy holds an early streaming output count.
                assistant(id: "msg-1", output: 2, requestKey: "request_id"),
                // Older audit lines have only `_audit_timestamp` and may lack a request id.
                assistant(id: "msg-2", output: 7, timestampKey: "_audit_timestamp", request: nil, requestKey: "request_id"),
                #"{"type":"result","usage":{"input_tokens":5000,"output_tokens":5000}}"#,
                #"{"type":"assistant","timestamp":"\#(yesterday)","request_id":"old","message":{"id":"msg-old","model":"m","usage":{"input_tokens":999,"output_tokens":999}}}"#,
            ], to: session.appendingPathComponent("audit.jsonl"))
        try write(
            [assistant(id: "msg-1", output: 152, requestKey: "requestId")],
            to: session.appendingPathComponent(".claude/projects/-sessions-sandbox/transcript.jsonl"))
        // Plugin and upload folders are never read.
        try write(
            [assistant(id: "msg-plugin", output: 999, requestKey: "request_id")],
            to: paths.claudeDesktopSessions[0].appendingPathComponent("skills-plugin/x/local_y/audit.jsonl"))
        try write(
            [assistant(id: "msg-upload", output: 999, requestKey: "request_id")],
            to: session.appendingPathComponent("uploads/local_z/audit.jsonl"))

        let usage = try #require(AgentLocalTokens.today(for: [.claude], now: now, paths: paths)[.claude])
        #expect(usage.tally.output == 152 + 7)
        #expect(usage.tally.input == 200)
        #expect(usage.tally.cacheRead == 2_000)
        #expect(usage.tally.cacheWrite == 100)
        // Sandbox working folders aren't the user's projects.
        #expect(usage.byProject.isEmpty)
    }

    @Test func coworkAddsToClaudeCodeAndThirdPartySessions() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = AgentPaths(home: home, environment: [:])
        try write(
            [
                #"{"type":"assistant","timestamp":"\#(stamp)","requestId":"cli-1","message":{"id":"cli-msg","model":"m","usage":{"input_tokens":10,"output_tokens":5}}}"#
            ], to: paths.claude.appendingPathComponent("projects/p/s.jsonl"))
        try write(
            [assistant(id: "msg-3p", output: 20, requestKey: "request_id")],
            to: paths.claudeDesktopSessions[1].appendingPathComponent("a/b/local_c/audit.jsonl"))
        let usage = try #require(AgentLocalTokens.today(for: [.claude], now: now, paths: paths)[.claude])
        #expect(usage.tally.input == 110)
        #expect(usage.tally.output == 25)
    }

    @Test func claudeDesktopAloneCountsAsClaude() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = AgentPaths(home: home, environment: [:])
        #expect(!AgentTool.detectedOnThisMac(paths, hasKey: { _ in false }).contains(.claude))
        try FileManager.default.createDirectory(at: paths.claudeDesktopSessions[0], withIntermediateDirectories: true)
        #expect(AgentTool.detectedOnThisMac(paths, hasKey: { _ in false }).contains(.claude))
        #expect(AgentLocalTokens.today(for: [.claude], now: now, paths: paths)[.claude] == nil)
    }

    @Test func sessionSearchStopsAtSessionFolders() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let root = home.appendingPathComponent("sessions", isDirectory: true)
        for folder in ["a/b/local_1", "a/b/local_1/outputs/local_nested", "a/c/local_2", "skills-plugin/x/local_3"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        let found = AgentLocalTokens.coworkSessions(in: [root]).map(\.lastPathComponent).sorted()
        #expect(found == ["local_1", "local_2"])
    }
}
