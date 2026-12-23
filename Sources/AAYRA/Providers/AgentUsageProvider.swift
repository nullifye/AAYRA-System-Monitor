import Foundation

struct AgentAllowance: Equatable, Identifiable, Codable, Sendable {
    let name: String
    let remaining: String
    let resetsAt: Date
    /// True when the provider reported a calendar date ("2027-01-20") rather than an instant. The reset is
    /// then shown as that day, without inventing a time of day; the stored instant is local midnight.
    var resetsAtIsDateOnly = false
    /// A server-reported allowance (or a percentage derived from its reported counts), never local token spend.
    let remainingPercent: Double?
    /// Dollars spent so far, as the server reported it, for a dollar budget. Can exceed the limit.
    var spentDollars: Double?
    var id: String { name }

    /// The reset as literally reported: a day for date-only resets, a day and time otherwise.
    var resetDescription: String {
        resetsAt.formatted(date: .abbreviated, time: resetsAtIsDateOnly ? .omitted : .shortened)
    }

    init(
        name: String, remaining: String, resetsAt: Date, resetsAtIsDateOnly: Bool = false,
        remainingPercent: Double? = nil, spentDollars: Double? = nil
    ) {
        self.name = name
        self.remaining = remaining
        self.resetsAt = resetsAt
        self.resetsAtIsDateOnly = resetsAtIsDateOnly
        self.remainingPercent = remainingPercent
        self.spentDollars = spentDollars
    }

    // Cached allowances from a previous build have no `resetsAtIsDateOnly` (treat them as instants) and no
    // `spentDollars` (their budgets then show only what is left).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        remaining = try container.decode(String.self, forKey: .remaining)
        resetsAt = try container.decode(Date.self, forKey: .resetsAt)
        resetsAtIsDateOnly = try container.decodeIfPresent(Bool.self, forKey: .resetsAtIsDateOnly) ?? false
        remainingPercent = try container.decodeIfPresent(Double.self, forKey: .remainingPercent)
        spentDollars = try container.decodeIfPresent(Double.self, forKey: .spentDollars)
    }
}

/// An account detail that isn't a resetting allowance, e.g. the plan or a credit balance.
struct AgentFact: Equatable, Identifiable, Codable, Sendable {
    let label: String
    let value: String
    var id: String { label }
}

struct AgentUsageStatus: Equatable, Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case claude = "Claude"
        case codex = "Codex"
        case copilot = "GitHub Copilot"
        case openCode = "OpenCode"
        case gemini = "Gemini CLI"
        // Raw values are persisted as cache keys: never rename them.
        case amp = "Amp"
        case antigravity = "Antigravity"
        case openRouter = "OpenRouter"
        case zai = "Z.ai"
        case ollama = "Ollama"

        /// Stable lowercase id, used by `AAYRA --json` and the API-key store.
        var slug: String {
            switch self {
            case .claude: "claude"
            case .codex: "codex"
            case .copilot: "copilot"
            case .openCode: "opencode"
            case .gemini: "gemini"
            case .amp: "amp"
            case .antigravity: "antigravity"
            case .openRouter: "openrouter"
            case .zai: "zai"
            case .ollama: "ollama"
            }
        }

        /// Providers read with an API key the user pasted in Settings, rather than an existing sign-in.
        var usesAPIKey: Bool { self == .openRouter || self == .zai || self == .ollama }
    }
    let kind: Kind
    let allowances: [AgentAllowance]
    let detail: String
    let checkedAt: Date?
    /// Shown in the detail panel only, so the cards keep their height.
    var facts: [AgentFact] = []
    /// The check never reached the provider (no connection, DNS failure…). It isn't counted against the
    /// provider's pacing, and the monitor tries again shortly instead of waiting for the next check.
    var waitingForNetwork = false
    var id: Kind { kind }

    /// Matches the headline on the account card: the allowance that runs out first.
    var menuBarRemainingPercent: Double? {
        allowances.compactMap(\.remainingPercent).filter { $0.isFinite && (0...100).contains($0) }.min()
    }

    static func unavailable(_ kind: Kind, _ reason: String) -> Self {
        .init(kind: kind, allowances: [], detail: reason, checkedAt: nil)
    }
}

enum AgentUsageProvider {
    /// Reads a recent Codex session file locally; only rate-limit events are parsed into results.
    static func codex(now: Date = Date(), directory: URL = FileManager.default.homeDirectoryForCurrentUser) -> AgentUsageStatus {
        let root = directory.appendingPathComponent(".codex/sessions", isDirectory: true)
        guard
            let files = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles])
        else { return .unavailable(.codex, "No local Codex sessions found") }
        var newest: (url: URL, date: Date)?
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                values.isRegularFile == true, let date = values.contentModificationDate,
                now.timeIntervalSince(date) < 900
            else { continue }
            if newest == nil || date > newest!.date { newest = (file, date) }
        }
        guard let file = newest?.url, let handle = try? FileHandle(forReadingFrom: file) else {
            return .unavailable(.codex, "No recent rate-limit snapshot; start a Codex session")
        }
        defer { try? handle.close() }
        let length = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: length > 1_000_000 ? length - 1_000_000 : 0)
        let data = handle.readDataToEndOfFile()
        let allowances = parseCodex(data, now: now)
        return allowances.isEmpty
            ? .unavailable(.codex, "Recent session has no valid allowance data")
            : .init(
                kind: .codex, allowances: allowances, detail: "Local Codex snapshot · may lag account usage",
                checkedAt: newest?.date)
    }

    static func parseCodex(_ data: Data, now: Date) -> [AgentAllowance] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true).reversed() where line.contains("rate_limits") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                object["type"] as? String == "event_msg",
                let payload = object["payload"] as? [String: Any], payload["type"] as? String == "token_count",
                let limits = payload["rate_limits"] as? [String: Any],
                let stamp = object["timestamp"] as? String,
                let observed = codexTimestamp(stamp),
                abs(now.timeIntervalSince(observed)) < 900
            else { continue }
            let windows = ["primary", "secondary"].compactMap { key -> AgentAllowance? in
                guard let meter = limits[key] as? [String: Any],
                    let used = (meter["used_percent"] as? NSNumber)?.doubleValue, used.isFinite, (0...100).contains(used),
                    let minutes = (meter["window_minutes"] as? NSNumber)?.intValue, minutes > 0,
                    let reset = AgentLocalTokens.date(meter["resets_at"]),
                    reset > now, reset < now.addingTimeInterval(35 * 86_400)
                else { return nil }
                let label = AgentAccountUsage.windowTitle(seconds: Double(minutes) * 60) ?? "\(minutes)-minute"
                return .init(
                    name: label, remaining: "\(Int((100 - used).rounded()))% remaining",
                    resetsAt: reset, remainingPercent: 100 - used)
            }
            if !windows.isEmpty { return windows }
        }
        return []
    }

    private static func codexTimestamp(_ text: String) -> Date? {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// OpenCode Desktop's own copy of the CLI (`rune-opencode.<channel>/cli/<version>/opencode-cli`), newest first,
    /// so a Mac with only the desktop app can still ask for account limits.
    static func openCodeDesktopCLIs(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
        let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        let channels = (try? FileManager.default.contentsOfDirectory(atPath: support.path)) ?? []
        var found: [(path: String, modified: Date)] = []
        for channel in channels where channel.hasPrefix("rune-opencode.") {
            let versions = support.appendingPathComponent("\(channel)/cli", isDirectory: true)
            let folders =
                (try? FileManager.default.contentsOfDirectory(
                    at: versions, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for folder in folders {
                let binary = folder.appendingPathComponent("opencode-cli")
                guard FileManager.default.isExecutableFile(atPath: binary.path) else { continue }
                let modified =
                    (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                found.append((binary.path, modified))
            }
        }
        return found.sorted { $0.modified > $1.modified }.map(\.path)
    }

    static func openCode(now: Date = Date()) -> AgentUsageStatus {
        let candidates =
            ["/opt/homebrew/bin/opencode", "/usr/local/bin/opencode", "/usr/bin/opencode"] + openCodeDesktopCLIs()
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return .unavailable(.openCode, "OpenCode CLI not found")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["api", "get", "/api/experimental/usage/limits"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return .unavailable(.openCode, "Could not reach OpenCode") }
        // The CLI uses its own authenticated service connection. Never read its credential store.
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { if process.isRunning { process.terminate() } }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return .unavailable(.openCode, "OpenCode allowance request failed") }
        let allowances = parseOpenCode(data, now: now)
        return allowances.isEmpty
            ? .unavailable(.openCode, "No account allowance reported by OpenCode")
            : .init(kind: .openCode, allowances: allowances, detail: "OpenCode account limits · experimental API", checkedAt: now)
    }

    static func parseOpenCode(_ data: Data, now: Date) -> [AgentAllowance] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let account = object["data"] as? [String: Any]
        else { return [] }
        var result: [AgentAllowance] = []
        if let go = account["go"] as? [String: Any] {
            for (key, label) in [("rolling", "Rolling"), ("weekly", "Weekly"), ("monthly", "Monthly")] {
                guard let meter = go[key] as? [String: Any], meter["limited"] as? Bool == true,
                    let used = (meter["percent"] as? NSNumber)?.doubleValue, used.isFinite, (0...100).contains(used),
                    let reset = AgentLocalTokens.date(meter["resetsAt"]), reset > now
                else { continue }
                result.append(
                    .init(
                        name: label, remaining: "\(Int((100 - used).rounded()))% remaining",
                        resetsAt: reset, remainingPercent: 100 - used))
            }
        }
        if let budgets = account["budgets"] as? [[String: Any]] {
            for budget in budgets {
                guard let limit = (budget["limit"] as? NSNumber)?.doubleValue, limit > 0,
                    let spent = (budget["spent"] as? NSNumber)?.doubleValue, spent.isFinite,
                    let reset = AgentLocalTokens.date(budget["resetsAt"]), reset > now
                else { continue }
                let name = budget["id"] as? String ?? "Budget"
                result.append(
                    .init(
                        name: name, remaining: String(format: "$%.2f of $%.2f remaining", max(0, limit - spent), limit),
                        resetsAt: reset,
                        remainingPercent: min(100, max(0, (limit - spent) / limit * 100)),
                        spentDollars: max(0, spent)))
            }
        }
        return result
    }
}
