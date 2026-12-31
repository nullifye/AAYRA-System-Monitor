import Foundation

/// Read only AAYRA's preferences. Widget layout and overrides stay in the widget domain.
struct MonitorPreferences: Equatable {
    typealias Key = AppSettings.Key
    static let domain = "com.raf.aayra"
    let agents: Set<AgentTool>
    let order: [AgentTool]
    let sections: Set<DetailKind>
    let interval: Int
    let unit: AppSettings.TemperatureUnit
    let showUsed: Bool
    let resetClock: Bool

    init(values: [String: Any], detected: Set<AgentTool>) {
        let choices = values[Key.agentChoices] as? [String: Bool] ?? [:]
        let automatic = AgentTool.defaultSelection(detected: detected)
        order = AgentTool.ordered(values[Key.agentOrder] as? [String] ?? []).filter(\.keepsLocalTokens)
        agents = Set(order.filter { choices[$0.rawValue] ?? automatic.contains($0) })
        let all: [DetailKind] = [.cpu, .memory, .storage, .gpu, .battery, .network]
        sections = Set(all.filter { values[Key.showsSection($0)] as? Bool ?? ($0 != .gpu) })
        let seconds = (values[Key.refreshInterval] as? NSNumber)?.intValue ?? 1
        interval = [1, 2, 5].contains(seconds) ? seconds : 1
        unit = AppSettings.TemperatureUnit(rawValue: values[Key.temperatureUnit] as? String ?? "") ?? .system
        showUsed = values[Key.agentShowUsed] as? Bool ?? false
        resetClock = values[Key.agentResetClock] as? Bool ?? false
    }

    static func load(detected: Set<AgentTool>) -> Self {
        let values = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        return Self(values: values, detected: detected)
    }
}
