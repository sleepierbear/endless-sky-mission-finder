import ESCore
import SwiftUI

struct DetailView: View {
    @Environment(AppModel.self) private var model
    @State private var revealed: Set<String> = []

    var body: some View {
        if let f = model.selectedFinding {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(f)
                    Divider()
                    facts(f)
                    if !f.planets.isEmpty || !f.systems.isEmpty || !f.shipGovernments.isEmpty {
                        Divider()
                        places(f)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView("Select a row", systemImage: "sidebar.right",
                                   description: Text("Details and the full list of places appear here."))
        }
    }

    private func header(_ f: Finding) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(f.faction).font(.title2.weight(.semibold))
            HStack(spacing: 6) {
                ThreadBadge(role: f.thread)
                Text(f.kind.rawValue).font(.caption).foregroundStyle(.secondary)
            }
            if model.showMissionNames || revealed.contains(f.id) {
                Text(f.missionName)
                    .font(.body.italic())
                    .textSelection(.enabled)
            } else {
                Button("Reveal mission name (spoiler)") { revealed.insert(f.id) }
                    .buttonStyle(.link)
            }
            Toggle("Done", isOn: Binding(get: { model.isDone(f.id) }, set: { model.setDone(f.id, $0) }))
                .toggleStyle(.checkbox)
        }
    }

    private func facts(_ f: Finding) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            row("Available", AnyView(AvailabilityBadge(finding: f)))
            row("How it's offered", AnyView(Text(f.offerType.rawValue)))
            row("Government", AnyView(Text(f.governmentText.isEmpty ? "—" : f.governmentText)))
            row("Repeatable", AnyView(Text(f.repeatable ? "Yes" : "No, one time only")))
            if case .chance(let p) = f.availability {
                row("Odds", AnyView(Text(oddsText(p, perShip: f.offerType == .boarding || f.offerType == .assisting))
                    .font(.caption).foregroundStyle(.secondary)))
            }
            if case .blockedByFleet = f.availability {
                row("Why", AnyView(Text("Your active fleet's firepower or cargo doesn't fit what this needs. Parking ships changes it.")
                    .font(.caption).foregroundStyle(.secondary)))
            }
        }
    }

    private func oddsText(_ p: Int, perShip: Bool) -> String {
        let chance = Double(p) / 100
        let visits = chance > 0 ? Int((log(0.1) / log(1 - min(chance, 0.999))).rounded(.up)) : 0
        let unit = perShip ? "ships" : "visits"
        if p >= 100 { return "Every check." }
        return "About \(visits) \(unit) for a 90% chance of seeing it."
    }

    private func row(_ label: String, _ value: AnyView) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            value
        }
    }

    @ViewBuilder private func places(_ f: Finding) -> some View {
        if !f.shipGovernments.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Offered by disabled ships of").font(.headline)
                ForEach(f.shipGovernments, id: \.self) { Text($0) }
            }
        } else {
            let list = f.planets.isEmpty ? f.systems : f.planets
            let isSystem = f.planets.isEmpty
            let unvisited = list.filter { !$0.visited }.count
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(isSystem ? "Systems" : "Planets").font(.headline)
                    Spacer()
                    Text(unvisited == 0 ? "all visited" : "\(unvisited) never \(isSystem ? "visited" : "landed")")
                        .font(.caption).foregroundStyle(unvisited > 0 ? .orange : .secondary)
                }
                if f.dependsOnArrivalDirection {
                    Text("Only when arriving from particular neighbouring systems.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(list.sorted { ($0.visited ? 1 : 0, $0.name) < ($1.visited ? 1 : 0, $1.name) }, id: \.self) { p in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: p.visited ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(p.visited ? Color.green : Color.orange)
                            .help(p.visited ? "You've been here" : "You've never been here")
                        VStack(alignment: .leading, spacing: 0) {
                            Text(p.name)
                            if !isSystem {
                                Text("\(p.system) · \(p.government)").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text(p.government).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .textSelection(.enabled)
                }
            }
        }
    }
}
