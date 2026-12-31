import SwiftUI

final class Appearance: ObservableObject {
    static let shared = Appearance()
    private let defaults = UserDefaults.standard
    @Published private var overrides = UserDefaults.standard.dictionary(forKey: "tileLooks") as? [String: String] ?? [:] {
        didSet { defaults.set(overrides, forKey: "tileLooks") }
    }

    func value(_ field: String, _ kind: TileKind?) -> String {
        if let kind, let local = overrides[field + kind.rawValue] { return local }
        return defaults.string(forKey: field) ?? (field == "style" ? "Bars" : field == "accent" ? "Theme" : "Auto")
    }

    func set(_ field: String, _ value: String, _ kind: TileKind?) {
        if let kind {
            overrides[field + kind.rawValue] = value
        } else {
            defaults.set(value, forKey: field)
            overrides = overrides.filter { !$0.key.hasPrefix(field) }
        }
    }

    func apply(_ kind: TileKind) {
        for field in ["style", "accent", "tint"] { set(field, value(field, kind), nil) }
    }

    @ViewBuilder func options(_ kind: TileKind?) -> some View {
        ForEach(["style", "accent"], id: \.self) { field in
            let items = field == "style" ? ["Bars", "Numbers", "Rings"] : ["Theme", "Cyan", "Green", "Amber"]
            Picker(field == "style" ? "Style" : "Color", selection: Binding(
                get: { self.value(field, kind) }, set: { self.set(field, $0, kind) })) {
                ForEach(items, id: \.self) { Text($0 == "Theme" ? "System Accent" : $0).tag($0) }
            }
        }
        Toggle("Keep Color When Inactive", isOn: Binding(
            get: { self.value("tint", kind) == "Always" },
            set: { self.set("tint", $0 ? "Always" : "Auto", kind) }))
        if let kind {
            Button("Use Global Settings") {
                self.overrides.removeValue(forKey: "tint" + kind.rawValue)
                self.overrides.removeValue(forKey: "style" + kind.rawValue)
                self.overrides.removeValue(forKey: "accent" + kind.rawValue)
            }
        }
    }
}

struct WidgetSettings: View {
    @ObservedObject var collection: WidgetCollection
    @ObservedObject var readings: Readings
    @State var page: Int

    var body: some View {
        TabView(selection: $page) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Choose which widgets to show together.").foregroundStyle(.secondary)
                HStack {
                    Button("Combine All") { collection.combine(collection.active) }
                    Button("Separate All") { collection.combine([]) }
                }
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 34, verticalSpacing: 11) {
                    GridRow { Text("Widget"); Text("Show"); Text("Combine") }.font(.headline)
                    ForEach(TileKind.individual, id: \.self) { kind in
                        GridRow {
                            Text(kind.rawValue)
                            Toggle("Show " + kind.rawValue, isOn: Binding(
                                get: { collection.active.contains(kind) },
                                set: { $0 ? collection.show(kind) : collection.remove(kind) }))
                                .disabled(collection.active == [kind])
                            Toggle("Combine " + kind.rawValue, isOn: Binding(
                                get: { collection.grouped.contains(kind) },
                                set: { collection.combine($0 ? collection.grouped.union([kind]) :
                                    collection.grouped.subtracting([kind])) }))
                                .disabled(!collection.active.contains(kind))
                        }.labelsHidden()
                    }
                }
                Spacer()
            }.padding().tabItem { Text("Widgets") }.tag(0)
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Follow AAYRA’s agent selection", isOn: $readings.followAgents)
                Text("Turn off to choose agents just for this widget.").foregroundStyle(.secondary)
                HStack {
                    Button("Select All") { readings.selected = Set(Readings.supported) }
                    Button("Clear All") { readings.selected = [] }
                }.disabled(readings.followAgents)
                Divider()
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                    GridItem(.flexible(), alignment: .leading)], spacing: 14) {
                    ForEach(readings.preferences.order) { agent in
                        Toggle(agent.name, isOn: Binding(get: { readings.selected.contains(agent) },
                            set: { enabled in
                                if enabled { readings.selected.insert(agent) }
                                else { readings.selected.remove(agent) }
                            }))
                    }
                }.disabled(readings.followAgents)
                Spacer()
                Text("Selecting Codex also shows its remaining limits from recent local sessions.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding().tabItem { Text("AI Agents") }.tag(1)
        }.padding().frame(width: 420, height: 460)
    }
}
