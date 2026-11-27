import ESCore
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List {
            Section("Show") {
                Picker("Threads", selection: $model.threadFilter) {
                    ForEach(ThreadFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                Toggle("Repeatable entries", isOn: $model.includeRepeatable)
                Toggle("Hide ones I've done", isOn: $model.hideDone)
                Toggle("Only places I've never landed", isOn: $model.neverVisitedOnly)
            }

            Section("Availability") {
                ForEach(AvailabilityGroup.allCases, id: \.self) { g in
                    Toggle(isOn: setBinding($model.availabilityGroups, g)) {
                        countedLabel(g.rawValue, model.count(g))
                    }
                }
            }

            Section("Type") {
                ForEach(EntryKind.allCases, id: \.self) { k in
                    Toggle(isOn: setBinding($model.kinds, k)) {
                        countedLabel(k.rawValue, model.count(k))
                    }
                }
            }

            Section {
                ForEach(model.factions, id: \.name) { f in
                    Toggle(isOn: setBinding($model.selectedFactions, f.name)) {
                        countedLabel(f.name, f.count)
                    }
                }
            } header: {
                HStack {
                    Text("Faction")
                    Spacer()
                    if !model.selectedFactions.isEmpty {
                        Button("All") { model.selectedFactions = [] }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            } footer: {
                if model.selectedFactions.isEmpty && !model.factions.isEmpty {
                    Text("Showing all factions. Tick some to narrow the list.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Sources") {
                if let save = model.saveURL {
                    LabeledContent("Save", value: save.deletingPathExtension().lastPathComponent)
                }
                if let data = model.dataURLs.first {
                    LabeledContent("Game data", value: gameLabel(data))
                        .help(data.path)
                }
                if model.dataURLs.count > 1 {
                    LabeledContent("Plugins", value: "\(model.dataURLs.count - 1)")
                }
                Button("Change Game Data…") { model.chooseGameData() }
                    .buttonStyle(.link)
            }
        }
        .listStyle(.sidebar)
    }

    private func countedLabel(_ title: String, _ count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private func gameLabel(_ url: URL) -> String {
        // ".../Endless Sky.app/Contents/Resources/data" -> "Endless Sky.app"
        let parts = url.pathComponents
        if let app = parts.last(where: { $0.hasSuffix(".app") }) { return app }
        return url.lastPathComponent
    }

    private func setBinding<T: Hashable>(_ set: Binding<Set<T>>, _ value: T) -> Binding<Bool> {
        Binding(
            get: { set.wrappedValue.contains(value) },
            set: { on in
                if on { set.wrappedValue.insert(value) } else { set.wrappedValue.remove(value) }
            })
    }
}
