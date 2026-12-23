import Foundation

/// DeepSeek Harness (the DeepSeek desktop app and its `dsh` CLI) keeps one event log per session under
/// `$DSH_HOME/sessions/<workspace>/session-<id>/`, normally `session.v4.jsonl.zstd`: JSONL compressed with
/// zstd as it is written. Each model reply is an `assistant/message` event with its own `usage` and time.
///
/// Only counts, the model, the working folder and the context window are read; message text is not kept.
/// The DeepSeek account sign-in in `.credentials.yaml` is never opened.
enum DeepSeekHarness {
    /// Larger logs are skipped rather than read in part.
    static let maximumCompressedSize = 32 << 20
    static let maximumLogSize = 128 << 20

    static func isSessionLog(_ file: URL) -> Bool {
        let name = file.lastPathComponent
        return name.hasPrefix("session.v") && (name.hasSuffix(".jsonl.zstd") || name.hasSuffix(".jsonl"))
    }

    /// The decoded JSONL of one session log, or nil if it can't be read in full.
    static func log(_ file: URL) -> Data? {
        guard let info = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
            info.isRegularFile == true, let size = info.fileSize, size <= maximumCompressedSize,
            let data = try? Data(contentsOf: file, options: .mappedIfSafe)
        else { return nil }
        guard file.pathExtension == "zstd" else { return data }
        return try? Zstd.decompress(data, limit: maximumLogSize)
    }

    /// Today's replies in one decoded log. `seen` holds reply ids across logs, so a reply copied into a forked
    /// session is counted once.
    static func tokens(_ log: Data, day: DateInterval, seen: inout Set<String>) -> AgentTokenUsage {
        var usage = AgentTokenUsage()
        var project: String?
        // A forked session first replays its parent's events, then marks where its own begin.
        var replaying = false
        let marksSeedEnd = log.range(of: Data("\"session/end-seed\"".utf8)) != nil
        for line in log.split(separator: 10) {
            switch eventType(line) {
            case "session":
                guard let event = object(line) else { continue }
                project = event["cwd"] as? String
                replaying = event["isSeeded"] as? Bool == true && marksSeedEnd
            case "session/end-seed":
                replaying = false
            case "assistant/message":
                guard !replaying, let event = object(line), let time = AgentLocalTokens.date(event["time"]),
                    day.contains(time), let data = event["data"] as? [String: Any],
                    let tally = tally(data["usage"] as? [String: Any])
                else { continue }
                let message = data["message"] as? [String: Any]
                if let id = message?["id"] as? String, !id.isEmpty, !seen.insert(id).inserted { continue }
                let source = message?["source"] as? [String: Any]
                usage.add(tally, model: source?["model"] as? String, project: project)
            default:
                continue
            }
        }
        return usage
    }

    /// How full the session's context was after its latest reply, against the window it last reported.
    static func context(_ log: Data, observedAt: Date) -> AgentContextReading? {
        var capacity: Int64?
        var model: String?
        var provider: String?
        var reading: AgentContextReading?
        for line in log.split(separator: 10) {
            switch eventType(line) {
            case "request/context":
                guard let data = object(line)?["data"] as? [String: Any] else { continue }
                capacity = AgentLocalTokens.count(data["contextWindow"]).flatMap { $0 > 0 ? $0 : nil } ?? capacity
                model = data["model"] as? String ?? model
                provider = data["provider"] as? String ?? provider
            case "compaction/end":
                reading = nil
            case "assistant/message":
                guard let event = object(line), let data = event["data"] as? [String: Any],
                    let tally = tally(data["usage"] as? [String: Any])
                else { continue }
                let source = (data["message"] as? [String: Any])?["source"] as? [String: Any]
                let replyModel = source?["model"] as? String ?? model
                let time = AgentLocalTokens.date(event["time"]) ?? observedAt
                let used = tally.total - tally.unclassified
                if let capacity {
                    reading = .init(
                        percent: min(100, Double(used) / Double(capacity) * 100), used: used, capacity: capacity,
                        model: replyModel, observedAt: time, detail: "Estimated context used from the last response")
                } else {
                    reading = .init(
                        percent: nil, used: used, capacity: nil, model: replyModel, observedAt: time,
                        detail: "Context capacity unavailable for this model")
                }
                reading?.lastResponse = tally
                reading?.provider = source?["provider"] as? String ?? provider
            default:
                continue
            }
        }
        return reading
    }

    /// `inputTokens` is fresh input only; cache reads are separate and `totalTokens` covers all three. Any part of
    /// the total not broken down (none today) is kept as unclassified so the day's total matches the app's.
    static func tally(_ usage: [String: Any]?) -> TokenTally? {
        guard let usage, let input = AgentLocalTokens.count(usage["inputTokens"]) else { return nil }
        var tally = TokenTally(
            input: input, output: AgentLocalTokens.count(usage["outputTokens"]) ?? 0,
            cacheRead: AgentLocalTokens.count(usage["cacheReadTokens"]) ?? 0,
            cacheWrite: AgentLocalTokens.count(usage["cacheWriteTokens"]) ?? 0)
        if let total = AgentLocalTokens.count(usage["totalTokens"]), total > tally.total {
            tally.unclassified = total - tally.total
        }
        return tally.total > 0 ? tally : nil
    }

    private static let typePrefix = Array("{\"type\":\"".utf8)

    /// The event's `type`, read from the start of the line, which the app always writes first, so large tool
    /// results are never parsed just to be skipped. Other lines are parsed in full.
    private static func eventType(_ line: Data.SubSequence) -> String? {
        if line.starts(with: typePrefix) {
            let rest = line.dropFirst(typePrefix.count)
            if let quote = rest.prefix(80).firstIndex(of: UInt8(ascii: "\"")) {
                return String(decoding: rest[rest.startIndex..<quote], as: UTF8.self)
            }
        }
        return object(line)?["type"] as? String
    }

    private static func object(_ line: Data.SubSequence) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any]
    }

    /// Session logs changed since `start`, newest first; nil past `limit` files, so a count is never partial.
    static func recentLogs(in root: URL, since start: Date, limit: Int = 250) -> [URL]? {
        guard
            let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles])
        else { return [] }
        var found: [(URL, Date)] = []
        for case let file as URL in enumerator where isSessionLog(file) {
            guard let info = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                info.isRegularFile == true, let modified = info.contentModificationDate, modified >= start
            else { continue }
            found.append((file, modified))
            guard found.count <= limit else { return nil }
        }
        return found.sorted { $0.1 > $1.1 }.map(\.0)
    }
}
