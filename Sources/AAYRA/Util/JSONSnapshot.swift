import Foundation

/// `AAYRA --json [system] [agents]`: prints one reading as JSON on stdout and exits, for scripts and
/// agents. It shows no UI, makes no network request and reads no credential. System values are sampled
/// once over about a second; agent allowances are the last ones the app checked, as saved in its
/// preferences, so they are only as fresh as the app's last check.
///
/// Like the diagnostic export, it leaves out identifying details: no IP or MAC addresses, Wi-Fi name,
/// serial numbers, volume names, process names or project folders. A value with no current reading is
/// left out, never shown as zero.
enum JSONSnapshot {
    static let schema = "aayra.snapshot.v1"
    /// Agent readings older than this are marked stale: two of Claude's five-minute check intervals.
    static let staleAfter: TimeInterval = 600

    enum Section: String, CaseIterable, Sendable { case system, agents }

    enum ExitCode {
        static let printed: Int32 = 0
        static let invalidArguments: Int32 = 2
        /// Only agents were asked for and the app has no saved allowance yet. The empty envelope still prints.
        static let noAgentData: Int32 = 4
    }

    static let usage = """
        Usage: AAYRA --json [system] [agents]

        Prints AAYRA's readings as JSON and exits. With no section, prints both.
          system   CPU, GPU, memory, storage, battery and network, sampled over about one second
          agents   agent allowances from the app's last check; nothing is fetched

        Exit codes: 0 printed, 2 invalid arguments, 4 only agents asked for and none saved yet.
        """

    enum Request: Equatable {
        case help
        case sections(Set<Section>)
    }

    /// The arguments after `--json`. Nil when one isn't understood.
    static func parse(_ arguments: [String]) -> Request? {
        var sections = Set<Section>()
        for argument in arguments {
            if argument == "--help" || argument == "-h" { return .help }
            guard let section = Section(rawValue: argument) else { return nil }
            sections.insert(section)
        }
        return .sections(sections.isEmpty ? Set(Section.allCases) : sections)
    }

    @MainActor
    static func run(_ arguments: [String]) -> Int32 {
        guard let request = parse(arguments) else {
            write(usage, to: .standardError)
            return ExitCode.invalidArguments
        }
        guard case .sections(let sections) = request else {
            write(usage, to: .standardOutput)
            return ExitCode.printed
        }
        let now = Date()
        let agents =
            sections.contains(.agents)
            ? AgentUsageThrottle.savedStatuses(from: defaults.data(forKey: AgentUsageThrottle.cacheKey), now: now)
            : nil
        let system = sections.contains(.system) ? SystemSampler.sample() : nil
        let snapshot = Snapshot(
            generatedAt: Date(), appVersion: appVersion, system: system,
            agents: agents.map { Self.agents($0, now: now) })
        write(encode(snapshot), to: .standardOutput)
        return sections == [.agents] && agents?.isEmpty != false ? ExitCode.noAgentData : ExitCode.printed
    }

    /// Run through a symlink on PATH, the process doesn't see the app bundle it lives in; follow the link.
    private static let appBundle: Bundle? = {
        if Bundle.main.bundleIdentifier != nil { return .main }
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        // …/AAYRA.app/Contents/MacOS/AAYRA → …/AAYRA.app
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return app.pathExtension == "app" ? Bundle(url: app) : nil
    }()

    /// AAYRA's own preferences, also when run outside its bundle (a symlink, or an unbundled debug build).
    private static var defaults: UserDefaults {
        if Bundle.main.bundleIdentifier != nil { return .standard }
        return UserDefaults(suiteName: appBundle?.bundleIdentifier ?? "com.raf.aayra") ?? .standard
    }

    private static var appVersion: String? {
        let version = appBundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? AppInfo.version
        return version.isEmpty ? nil : version
    }

    static func encode(_ snapshot: Snapshot) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func write(_ text: String, to handle: FileHandle) {
        handle.write(Data((text + "\n").utf8))
    }

    /// A fraction as a percentage with one decimal: 0.12345 → 12.3.
    static func percent(_ fraction: Double) -> Double { (fraction * 1_000).rounded() / 10 }

    /// Stable lowercase keys, so scripts don't depend on display names.
    static func id(_ kind: AgentUsageStatus.Kind) -> String {
        switch kind {
        case .claude: "claude"
        case .codex: "codex"
        case .copilot: "copilot"
        case .openCode: "opencode"
        case .gemini: "gemini"
        }
    }

    static func agents(_ statuses: [AgentUsageStatus], now: Date) -> [String: Agent] {
        Dictionary(
            uniqueKeysWithValues: statuses.map { status in
                let age = status.checkedAt.map { max(0, Int(now.timeIntervalSince($0))) }
                let agent = Agent(
                    name: status.kind.rawValue, checkedAt: status.checkedAt, ageSeconds: age,
                    stale: age.map { Double($0) > staleAfter } ?? true,
                    allowances: status.allowances.map { allowance in
                        let left = allowance.remainingPercent.map { (($0 * 10).rounded()) / 10 }
                        return .init(
                            name: allowance.name, remainingPercent: left,
                            usedPercent: left.map { ((100 - $0) * 10).rounded() / 10 },
                            spentDollars: allowance.spentDollars, remainingText: allowance.remaining,
                            resetsAt: allowance.resetsAt, resetsAtIsDateOnly: allowance.resetsAtIsDateOnly)
                    },
                    facts: status.facts.isEmpty ? nil : status.facts)
                return (id(status.kind), agent)
            })
    }

    // MARK: Output shape (`aayra.snapshot.v1`)

    struct Snapshot: Encodable {
        var schema = JSONSnapshot.schema
        let generatedAt: Date
        let appVersion: String?
        let system: System?
        let agents: [String: Agent]?
    }

    struct Agent: Encodable, Equatable {
        struct Allowance: Encodable, Equatable {
            let name: String
            let remainingPercent: Double?
            let usedPercent: Double?
            /// Dollar budgets only: what was spent, which can exceed the limit.
            let spentDollars: Double?
            /// The allowance as the provider worded it, e.g. "$12.40 of $50.00 remaining".
            let remainingText: String
            let resetsAt: Date
            /// The provider gave a day, not a time: `resetsAt` is local midnight of that day.
            let resetsAtIsDateOnly: Bool
        }
        let name: String
        let checkedAt: Date?
        let ageSeconds: Int?
        let stale: Bool
        let allowances: [Allowance]
        let facts: [AgentFact]?
    }

    struct System: Encodable {
        struct CPU: Encodable {
            let usagePercent: Double
            let userPercent: Double
            let systemPercent: Double
            let logicalCores: Int
            let performanceCores: Int
            let efficiencyCores: Int
        }
        struct GPU: Encodable {
            let usagePercent: Double
            let memoryInUseBytes: UInt64
        }
        struct Memory: Encodable {
            let totalBytes: UInt64
            let usedBytes: UInt64
            let usedPercent: Double
            let appBytes: UInt64
            let wiredBytes: UInt64
            let compressedBytes: UInt64
            let cachedBytes: UInt64
            let swapUsedBytes: UInt64
            let pressure: String
        }
        struct Storage: Encodable {
            let totalBytes: Int64
            let availableBytes: Int64
            let usedBytes: Int64
            let usedPercent: Double
        }
        struct Battery: Encodable {
            let chargePercent: Double
            let state: String
            let minutesToEmpty: Int?
            let minutesToFull: Int?
            let cycleCount: Int?
            /// "Maximum Capacity" as System Settings shows it, else the gauge's capacity against design.
            let healthPercent: Double?
            let condition: String?
            let temperatureC: Double?
            /// Positive while charging, negative while discharging.
            let powerWatts: Double?
            let adapterWatts: Int?
        }
        struct Network: Encodable {
            /// "Wi-Fi", "Ethernet", "Offline"…
            let connection: String
            let downloadBytesPerSec: Double
            let uploadBytesPerSec: Double
            let vpnConnected: Bool
        }
        let cpu: CPU?
        let gpu: GPU?
        let memory: Memory?
        let storage: Storage?
        let battery: Battery?
        let network: Network
        /// nominal, fair, serious or critical.
        let thermalState: String
        let uptimeSeconds: Int?
    }
}

/// One round of system readings, taken the way the panel takes them.
private enum SystemSampler {
    private final class HealthBox: @unchecked Sendable {
        var value: BatteryProvider.ReportedHealth?
    }

    @MainActor
    static func sample() -> JSONSnapshot.System {
        let cpu = CPUProvider()
        let network = NetworkProvider()
        _ = cpu.sample()
        _ = network.sample()
        // Rates and load need two readings; the battery's System Settings health (system_profiler, about a
        // second) is fetched during the same wait.
        let battery = BatteryProvider.sample()
        let health = HealthBox()
        let done = DispatchSemaphore(value: 0)
        if battery != nil {
            Task.detached {
                health.value = await BatteryProvider.fetchReportedHealth()
                done.signal()
            }
        } else {
            done.signal()
        }
        Thread.sleep(forTimeInterval: 1)
        let load = cpu.sample()
        let rates = network.sample()
        _ = done.wait(timeout: .now() + 5)

        let percent = JSONSnapshot.percent
        return .init(
            cpu: load.map {
                .init(
                    usagePercent: percent($0.total), userPercent: percent($0.user), systemPercent: percent($0.system),
                    logicalCores: $0.perCoreUsage.count, performanceCores: cpu.performanceCores,
                    efficiencyCores: cpu.efficiencyCores)
            },
            gpu: GPUProvider.sample().map { .init(usagePercent: percent($0.device), memoryInUseBytes: $0.memoryInUse) },
            memory: MemoryProvider.sample().map {
                .init(
                    totalBytes: $0.total, usedBytes: $0.used, usedPercent: percent($0.usedFraction), appBytes: $0.app,
                    wiredBytes: $0.wired, compressedBytes: $0.compressed, cachedBytes: $0.cached,
                    swapUsedBytes: $0.swapUsed, pressure: "\($0.pressure)")
            },
            storage: DiskProvider.sample().map {
                .init(
                    totalBytes: $0.total, availableBytes: $0.available, usedBytes: $0.used,
                    usedPercent: percent($0.usedFraction))
            },
            battery: battery.map { stats in
                let reported = health.value
                return .init(
                    chargePercent: percent(stats.charge), state: "\(stats.state)", minutesToEmpty: stats.minutesToEmpty,
                    minutesToFull: stats.minutesToFull, cycleCount: stats.cycleCount,
                    healthPercent: (reported?.maximumCapacity ?? stats.computedHealth).map(percent),
                    condition: reported?.condition ?? stats.condition, temperatureC: stats.temperatureC,
                    powerWatts: stats.powerWatts.map { ($0 * 100).rounded() / 100 }, adapterWatts: stats.adapterWatts)
            },
            network: .init(
                connection: rates.interfaceKind, downloadBytesPerSec: rates.downloadBytesPerSec.rounded(),
                uploadBytesPerSec: rates.uploadBytesPerSec.rounded(), vpnConnected: rates.isVPNConnected),
            thermalState: thermalState(ProcessInfo.processInfo.thermalState),
            uptimeSeconds: MachineInfo.bootDate.map { max(0, Int(Date().timeIntervalSince($0))) })
    }

    private static func thermalState(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}
