import AppKit
import ESCore
import Foundation
import Observation
import UniformTypeIdentifiers

enum ThreadFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case threads = "Threads only"
    case oneOffs = "One-offs only"
    var id: String { rawValue }
}

@MainActor
@Observable
final class AppModel {
    // Inputs
    var saveURL: URL?
    var dataURLs: [URL] = []

    // Results
    private(set) var result: AnalysisResult?
    private(set) var isLoading = false
    var errorMessage: String?

    // Filters
    var searchText = ""
    var selectedFactions: Set<String> = []
    var availabilityGroups: Set<AvailabilityGroup> = Set(AvailabilityGroup.allCases)
    var kinds: Set<EntryKind> = Set(EntryKind.allCases)
    var threadFilter: ThreadFilter = .all
    var includeRepeatable = true
    var hideDone = false
    var neverVisitedOnly = false
    var showMissionNames = false

    // Table state
    var selection: Finding.ID?
    var sortOrder: [KeyPathComparator<Finding>] = [
        KeyPathComparator(\Finding.faction),
        KeyPathComparator(\Finding.availability.sortKey),
    ]
    var showInspector = true

    private(set) var done: Set<String> = []

    private enum Keys {
        static let save = "savePath"
        static let data = "dataPaths"
        static let showNames = "showMissionNames"
        static func done(_ pilot: String) -> String { "done." + pilot }
    }

    init() {
        let d = UserDefaults.standard
        showMissionNames = d.bool(forKey: Keys.showNames)
        if let p = d.string(forKey: Keys.save), FileManager.default.fileExists(atPath: p) {
            saveURL = URL(fileURLWithPath: p)
        } else {
            saveURL = GamePaths.mostRecentSave()
        }
        if let paths = d.stringArray(forKey: Keys.data), !paths.isEmpty,
           paths.allSatisfy({ FileManager.default.fileExists(atPath: $0) }) {
            dataURLs = paths.map { URL(fileURLWithPath: $0) }
        } else {
            dataURLs = GamePaths.detectDataDirectories(pluginsFor: saveURL)
        }
    }

    // MARK: - Loading

    func reload() {
        guard let save = saveURL else {
            errorMessage = "Choose a save file to analyse."
            return
        }
        guard !dataURLs.isEmpty else {
            errorMessage = "Couldn't find Endless Sky's game data. Choose the Endless Sky app or its data folder."
            return
        }
        UserDefaults.standard.set(save.path, forKey: Keys.save)
        UserDefaults.standard.set(dataURLs.map(\.path), forKey: Keys.data)
        isLoading = true
        errorMessage = nil
        let dirs = dataURLs
        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated) {
                    try Analyzer.run(dataDirectories: dirs, save: save)
                }.value
                self.result = r
                self.done = Set(UserDefaults.standard.stringArray(forKey: Keys.done(r.pilotName)) ?? [])
                self.selection = nil
            } catch {
                self.errorMessage = "Couldn't read the files: \(error.localizedDescription)"
            }
            self.isLoading = false
        }
    }

    func chooseSave() {
        let panel = NSOpenPanel()
        panel.title = "Choose an Endless Sky save"
        panel.allowedContentTypes = [.plainText]
        panel.directoryURL = GamePaths.savesFolder
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { useSave(url) }
    }

    func useSave(_ url: URL) {
        saveURL = url
        // Re-pick plugin data for this pilot, keeping the chosen game data folder.
        if let main = dataURLs.first {
            dataURLs = [main] + GamePaths.pluginDataFolders(enabledIn: url)
        }
        reload()
    }

    func chooseGameData() {
        let panel = NSOpenPanel()
        panel.title = "Choose the Endless Sky app or its data folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application, .folder]
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = GamePaths.resolveDataFolder(url) else {
            errorMessage = "That doesn't look like Endless Sky or a data folder."
            return
        }
        dataURLs = [data] + GamePaths.pluginDataFolders(enabledIn: saveURL)
        reload()
    }

    func persistPreferences() {
        UserDefaults.standard.set(showMissionNames, forKey: Keys.showNames)
    }

    // MARK: - Done tracking

    func isDone(_ id: String) -> Bool { done.contains(id) }

    func setDone(_ id: String, _ value: Bool) {
        if value { done.insert(id) } else { done.remove(id) }
        if let pilot = result?.pilotName {
            UserDefaults.standard.set(Array(done).sorted(), forKey: Keys.done(pilot))
        }
    }

    // MARK: - Filtering

    var allFindings: [Finding] { result?.findings ?? [] }

    var factions: [(name: String, count: Int)] {
        let counts = Dictionary(grouping: allFindings, by: \.faction).mapValues(\.count)
        return counts.keys.sorted().map { ($0, counts[$0]!) }
    }

    func count(_ group: AvailabilityGroup) -> Int { allFindings.filter { $0.availability.group == group }.count }
    func count(_ kind: EntryKind) -> Int { allFindings.filter { $0.kind == kind }.count }

    var visibleFindings: [Finding] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let rows = allFindings.filter { f in
            if !selectedFactions.isEmpty, !selectedFactions.contains(f.faction) { return false }
            if !availabilityGroups.contains(f.availability.group) { return false }
            if !kinds.contains(f.kind) { return false }
            switch threadFilter {
            case .all: break
            case .threads: if !f.thread.isThread { return false }
            case .oneOffs: if f.thread.isThread { return false }
            }
            if !includeRepeatable, f.repeatable { return false }
            if hideDone, done.contains(f.id) { return false }
            if neverVisitedOnly, !f.neverBeenThere { return false }
            if !q.isEmpty {
                var hay = [f.faction, f.whereText, f.governmentText, f.kind.rawValue, f.offerType.rawValue]
                hay += f.planets.flatMap { [$0.name, $0.system] } + f.systems.map(\.name)
                if showMissionNames { hay.append(f.missionName) }
                if !hay.contains(where: { $0.lowercased().contains(q) }) { return false }
            }
            return true
        }
        return rows.sorted(using: sortOrder)
    }

    var selectedFinding: Finding? {
        guard let id = selection else { return nil }
        return allFindings.first { $0.id == id }
    }

    func resetFilters() {
        searchText = ""
        selectedFactions = []
        availabilityGroups = Set(AvailabilityGroup.allCases)
        kinds = Set(EntryKind.allCases)
        threadFilter = .all
        includeRepeatable = true
        hideDone = false
        neverVisitedOnly = false
    }

    // MARK: - Export

    func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "\(result?.pilotName ?? "Endless Sky") missions.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var header = ["Faction", "Where", "Available", "How it's offered", "Government", "Type", "Thread",
                      "Landed there before", "Repeatable", "Done"]
        if showMissionNames { header.append("Mission name") }
        var lines = [header.map(csvField).joined(separator: ",")]
        for f in visibleFindings {
            var fields = [f.faction, f.whereText, f.availabilityText, f.offerType.rawValue, f.governmentText,
                          f.kind.rawValue, f.thread.rawValue, f.visitedText, f.repeatable ? "Yes" : "No",
                          isDone(f.id) ? "Yes" : "No"]
            if showMissionNames { fields.append(f.missionName) }
            lines.append(fields.map(csvField).joined(separator: ","))
        }
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = "Couldn't save the CSV: \(error.localizedDescription)"
        }
    }

    private func csvField(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }
}
