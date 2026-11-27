import ESCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            mainArea
        }
        .inspector(isPresented: $model.showInspector) {
            DetailView()
                .inspectorColumnWidth(min: 260, ideal: 320, max: 420)
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Planet, system or faction")
        .toolbar { toolbarContent }
        .onChange(of: model.showMissionNames) { model.persistPreferences() }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil && model.result != nil },
            set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    @ViewBuilder private var mainArea: some View {
        if model.isLoading && model.result == nil {
            ProgressView("Reading game data and save…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.result == nil {
            ContentUnavailableView {
                Label("No save loaded", systemImage: "airplane.departure")
            } description: {
                Text(model.errorMessage ?? "Choose an Endless Sky save to see what you haven't seen yet.")
            } actions: {
                Button("Open Save…") { model.chooseSave() }
                    .buttonStyle(.borderedProminent)
                Button("Choose Game Data…") { model.chooseGameData() }
            }
        } else {
            VStack(spacing: 0) {
                SummaryBar()
                Divider()
                FindingsTable()
            }
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                ForEach(GamePaths.allSaves(), id: \.self) { url in
                    Button(url.deletingPathExtension().lastPathComponent) { model.useSave(url) }
                }
                Divider()
                Button("Other Save…") { model.chooseSave() }
            } label: {
                Label("Save", systemImage: "person.crop.circle")
            } primaryAction: {
                model.chooseSave()
            }
            .help("Choose which pilot to analyse")

            Button { model.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                .help("Re-read the save and game data")
                .disabled(model.isLoading)

            Toggle(isOn: Binding(get: { model.showMissionNames }, set: { model.showMissionNames = $0 })) {
                Label("Mission Names", systemImage: model.showMissionNames ? "eye" : "eye.slash")
            }
            .help(model.showMissionNames ? "Hide mission names" : "Show mission names (spoilers)")

            Button { model.exportCSV() } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .help("Export the visible rows as CSV")
                .disabled(model.result == nil)

            Button { model.showInspector.toggle() } label: { Label("Details", systemImage: "sidebar.right") }
                .help("Show or hide details")
        }
    }
}

struct SummaryBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let r = model.result {
            let all = r.findings
            let guaranteed = all.filter { $0.availability == .guaranteed }.count
            let threads = all.filter { $0.thread.isThread }.count
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.pilotName).font(.headline)
                    Text("\(r.gameDate.description) · visited \(r.visitedSystems) systems, \(r.visitedPlanets) planets")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                stat("\(all.count)", "unseen")
                stat("\(guaranteed)", "guaranteed")
                stat("\(threads)", "in threads")
                stat("\(model.visibleFindings.count)", "showing")
                if model.isLoading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.title3.monospacedDigit().weight(.semibold))
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minWidth: 56)
    }
}

struct FindingsTable: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Table(model.visibleFindings, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Done") { f in
                Toggle("Done", isOn: Binding(get: { model.isDone(f.id) }, set: { model.setDone(f.id, $0) }))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
            }
            .width(38)

            TableColumn("Faction", value: \.faction) { f in
                Text(f.faction).foregroundStyle(model.isDone(f.id) ? .secondary : .primary)
            }
            .width(min: 90, ideal: 120)

            TableColumn("Where", value: \.whereText) { f in
                Text(f.whereText)
                    .lineLimit(2)
                    .help(f.whereText)
            }
            .width(min: 180, ideal: 280)

            TableColumn("Available", value: \.availability.sortKey) { f in
                AvailabilityBadge(finding: f)
            }
            .width(min: 110, ideal: 150)

            TableColumn("Thread", value: \.thread.rawValue) { f in
                ThreadBadge(role: f.thread)
            }
            .width(min: 100, ideal: 130)

            TableColumn("How offered", value: \.offerType.rawValue) { f in
                Text(f.offerType.rawValue).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 130)

            TableColumn("Type", value: \.kind.rawValue) { f in
                Text(f.kind.rawValue).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 110)

            TableColumn("Landed", value: \.visitedText) { f in
                Text(f.visitedText)
                    .foregroundStyle(f.neverBeenThere ? Color.orange : Color.secondary)
            }
            .width(min: 50, ideal: 70)
        }
        .overlay {
            if model.visibleFindings.isEmpty && !model.allFindings.isEmpty {
                ContentUnavailableView {
                    Label("Nothing matches", systemImage: "line.3.horizontal.decrease.circle")
                } actions: {
                    Button("Reset Filters") { model.resetFilters() }
                }
            }
        }
    }
}

struct AvailabilityBadge: View {
    let finding: Finding

    var body: some View {
        switch finding.availability {
        case .guaranteed:
            Label(finding.availabilityText, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .help(finding.availabilityText)
        case .chance(let p):
            HStack(spacing: 6) {
                Gauge(value: Double(p), in: 0...100) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .frame(width: 36)
                    .tint(p >= 50 ? .green : (p >= 10 ? .yellow : .orange))
                Text(finding.availabilityText).lineLimit(1)
            }
            .help(finding.availabilityText)
        case .conditional:
            Label(finding.availabilityText, systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
                .help(finding.availabilityText)
        case .blockedByFleet:
            Label(finding.availabilityText, systemImage: "xmark.circle")
                .foregroundStyle(.red)
                .help(finding.availabilityText)
        }
    }
}

struct ThreadBadge: View {
    let role: ThreadRole

    var color: Color {
        switch role {
        case .starts: return .blue
        case .continues: return .purple
        case .final: return .teal
        case .storyOneOff: return .yellow
        case .oneOff: return .gray
        }
    }

    var body: some View {
        Text(role.rawValue)
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.35)))
            .help(role.helpText)
    }
}

extension ThreadRole {
    var helpText: String {
        switch self {
        case .starts: return "The first mission of a series. More missions follow it."
        case .continues: return "Continues a series you've already started. More follows."
        case .final: return "Closes out a series."
        case .storyOneOff: return "A single scene that only appears because of story progress you've made."
        case .oneOff: return "Standalone."
        }
    }
}
