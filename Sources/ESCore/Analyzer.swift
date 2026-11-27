import Foundation

public enum OfferType: String, Codable, CaseIterable, Sendable {
    case spaceport = "Spaceport"
    case landing = "On landing"
    case boarding = "Boarding a disabled ship"
    case assisting = "Assisting a disabled ship"
    case entering = "Entering the system"
    case transition = "Jumping between systems"
    case shipyard = "Shipyard"
    case outfitter = "Outfitter"
    case job = "Job board"

    static func from(keyword: String) -> OfferType? {
        switch keyword {
        case "landing": return .landing
        case "boarding": return .boarding
        case "assisting": return .assisting
        case "entering": return .entering
        case "transition": return .transition
        case "shipyard": return .shipyard
        case "outfitter": return .outfitter
        case "job": return .job
        default: return nil
        }
    }
}

public enum EntryKind: String, Codable, CaseIterable, Sendable {
    case mission = "Mission"
    case scene = "Short scene"
    case encounter = "Random encounter"
    case shipEncounter = "Ship encounter"
    case observation = "Observation"
}

public enum ThreadRole: String, Codable, CaseIterable, Sendable {
    case starts = "Starts a chain"
    case continues = "Next part"
    case final = "Final part"
    case storyOneOff = "One-off (unlocked by story)"
    case oneOff = "One-off"

    public var isThread: Bool { self == .starts || self == .continues || self == .final }
}

public enum Availability: Codable, Hashable, Sendable {
    /// Will be offered the next time you're there.
    case guaranteed
    /// Offered with this percent chance each time the game checks.
    case chance(Int)
    /// Depends on something the save can't settle (where you arrive from, etc.).
    case conditional(String)
    /// Only your current fleet blocks it.
    case blockedByFleet

    public var label: String {
        switch self {
        case .guaranteed: return "Yes"
        case .chance(let p): return "\(p)% chance"
        case .conditional(let why): return why
        case .blockedByFleet: return "Not with your current fleet"
        }
    }

    /// Lower sorts first: certain, then likely, then unlikely, then conditional.
    public var sortKey: Int {
        switch self {
        case .guaranteed: return 0
        case .chance(let p): return 100 - p + 1
        case .conditional: return 200
        case .blockedByFleet: return 300
        }
    }

    public var group: AvailabilityGroup {
        switch self {
        case .guaranteed: return .guaranteed
        case .chance: return .chance
        case .conditional: return .conditional
        case .blockedByFleet: return .blocked
        }
    }
}

public enum AvailabilityGroup: String, CaseIterable, Codable, Sendable {
    case guaranteed = "Guaranteed"
    case chance = "Chance-based"
    case conditional = "Conditional"
    case blocked = "Blocked by fleet"
}

public struct Place: Codable, Hashable, Sendable {
    public var name: String
    public var system: String
    public var government: String
    public var visited: Bool
}

/// One mission, scene or encounter the pilot can now get but has never been offered.
public struct Finding: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    /// The mission's internal name. This can be a spoiler; the UI hides it by default.
    public var missionName: String
    public var faction: String
    public var kind: EntryKind
    public var offerType: OfferType
    public var availability: Availability
    public var thread: ThreadRole
    public var repeatable: Bool
    /// Planets where it can be offered (empty for ship and system-based entries).
    public var planets: [Place]
    /// Systems where it can trigger, for "entering" missions.
    public var systems: [Place]
    /// Governments of the ships that offer it, for boarding/assisting missions.
    public var shipGovernments: [String]
    public var dependsOnArrivalDirection: Bool
    public var sourceFile: String

    public var governments: [String] {
        if !shipGovernments.isEmpty { return shipGovernments }
        let all = (planets.isEmpty ? systems : planets).map(\.government)
        return Array(Set(all)).sorted()
    }

    public var governmentText: String { governments.joined(separator: ", ") }

    public var whereText: String {
        if !shipGovernments.isEmpty { return "Ships of " + shipGovernments.joined(separator: ", ") }
        let list = planets.isEmpty ? systems : planets
        if list.isEmpty { return "Anywhere" }
        let isSystem = planets.isEmpty
        if list.count <= 3 {
            return list.map { isSystem ? $0.name : "\($0.name) (\($0.system))" }.joined(separator: "; ")
        }
        let examples = list.prefix(3).map(\.name).joined(separator: ", ")
        return "Any of \(list.count) \(isSystem ? "systems" : "planets"), e.g. \(examples)"
    }

    public var visitedText: String {
        if !shipGovernments.isEmpty { return "—" }
        let list = planets.isEmpty ? systems : planets
        if list.isEmpty { return "—" }
        let n = list.filter(\.visited).count
        if list.count == 1 { return n == 1 ? "Yes" : "No" }
        return "\(n) of \(list.count)"
    }

    public var neverBeenThere: Bool {
        let list = planets.isEmpty ? systems : planets
        return !list.isEmpty && !list.contains(where: \.visited)
    }

    public var availabilityText: String {
        var s = availability.label
        if case .chance = availability {
            s += (offerType == .boarding || offerType == .assisting) ? " per ship" : " per visit"
        }
        if case .guaranteed = availability {
            if dependsOnArrivalDirection { s = "Yes, when you jump in from the right direction" }
            else if offerType == .entering { s = "Yes, when you jump in" }
        }
        return s
    }
}

public struct AnalysisResult: Sendable {
    public var findings: [Finding]
    public var pilotName: String
    public var gameDate: GameDate
    public var visitedSystems: Int
    public var visitedPlanets: Int
    public var missionCount: Int
}

public enum Analyzer {
    /// Analyse a save against one or more data folders (game data first, then any plugins).
    public static func run(dataDirectories: [URL], save saveURL: URL) throws -> AnalysisResult {
        let data = try GameData(dataDirectories: dataDirectories)
        let save = try SaveGame(url: saveURL)
        data.apply(changes: save.changes)
        return analyze(data: data, save: save)
    }

    public static func analyze(data: GameData, save: SaveGame) -> AnalysisResult {
        let context = ConditionContext(save: save, data: data)
        let threads = ThreadGraph(data: data)
        var findings: [Finding] = []
        let allPlanets = data.planets.keys.filter { data.isValidPlanet($0) }.sorted()

        for (id, node) in data.missionNodes {
            if node.source.contains("_deprecated") { continue }
            guard let f = evaluate(id: id, node: node, data: data, save: save, context: context,
                                   threads: threads, allPlanets: allPlanets) else { continue }
            findings.append(f)
        }
        findings.sort { ($0.faction, $0.availability.sortKey, $0.whereText) < ($1.faction, $1.availability.sortKey, $1.whereText) }
        return AnalysisResult(findings: findings, pilotName: save.pilotName, gameDate: save.date,
                              visitedSystems: save.visitedSystems.count, visitedPlanets: save.visitedPlanets.count,
                              missionCount: data.missionNodes.count)
    }

    private static func hasText(_ node: DataNode) -> Bool {
        for c in node.children {
            if ["dialog", "conversation", "message"].contains(c.tokens[0]) { return true }
        }
        return false
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private static func evaluate(id: String, node: DataNode, data: GameData, save: SaveGame,
                                 context: ConditionContext, threads: ThreadGraph,
                                 allPlanets: [String]) -> Finding? {
        var offer = OfferType.spaceport
        var repeatCount = 1
        var source: String?
        var filter: LocationFilter?
        var toOffer: DataNode?
        var toFail: DataNode?
        var offerText = false
        var enterText = false
        var name = id
        for c in node.children {
            let k = c.tokens[0]
            if let t = OfferType.from(keyword: k), c.size == 1 { offer = t; continue }
            switch k {
            case "repeat": repeatCount = c.token(1).flatMap(Int.init) ?? 0
            case "source":
                if let s = c.token(1) { source = s } else { filter = LocationFilter(node: c) }
            case "name": if let n = c.token(1) { name = n }
            default: break
            }
            if c.starts("to", "offer") { toOffer = c }
            if c.starts("to", "fail") { toFail = c }
            if c.starts("on", "offer"), hasText(c) { offerText = true }
            if c.starts("on", "enter"), hasText(c) { enterText = true }
        }
        if offer == .job { return nil }
        // Only entries the player will actually see or read.
        guard offerText || enterText else { return nil }
        // Missions offered before are not new; repeatable ones seen once are not "unseen".
        let offered = save.conditions[id + ": offered"] ?? 0
        if offered > 0 { return nil }

        context.hideFleet = false
        context.randomOverride = nil
        let ev = ConditionEvaluator(context: context)
        var result = toOffer.map(ev.set) ?? .known(1)
        var blockedByFleet = false
        if result.v == 0 {
            // Would it pass if fleet-derived values were different?
            guard result.usedFleet, let t = toOffer else { return nil }
            context.hideFleet = true
            let alt = ev.set(t)
            context.hideFleet = false
            guard alt.v == nil, alt.tags == [.fleetState] || alt.tags == [.fleetState, .random] else { return nil }
            blockedByFleet = true
            result = alt
        }
        if let tf = toFail, !tf.children.isEmpty {
            let fv = ev.set(tf)
            if let v = fv.v, v != 0 { return nil }
            if fv.v == nil { result.tags.formUnion(fv.tags) }
        }

        // Where can it be offered?
        var planets: [String] = []
        var systems: [String] = []
        var shipGovs: [String] = []
        switch offer {
        case .boarding, .assisting:
            shipGovs = filter.map { Array($0.governments).sorted() } ?? []
        case .entering, .transition:
            if let f = filter, !f.isEmpty {
                systems = data.systems.keys.filter { f.matches(system: $0, in: data, save: save) }.sorted()
                if systems.isEmpty { return nil }
            }
        default:
            var candidates: [String]?
            if let s = source { candidates = data.isValidPlanet(s) ? [s] : [] }
            if let f = filter, !f.isEmpty {
                candidates = (candidates ?? allPlanets).filter { f.matches(planet: $0, in: data, save: save) }
            }
            if var c = candidates {
                if offer == .spaceport { c = c.filter { data.planets[$0]?.hasSpaceport == true } }
                if c.isEmpty { return nil }
                planets = c
            }
        }

        // Availability
        let availability: Availability
        if blockedByFleet {
            availability = .blockedByFleet
        } else if let v = result.v {
            availability = v != 0 ? .guaranteed : .conditional("Unknown")
        } else if result.tags == [.random], let t = toOffer {
            var hits = 0
            for r in 0..<100 {
                context.randomOverride = Int64(r)
                if let v = ev.set(t).v, v != 0 { hits += 1 }
            }
            context.randomOverride = nil
            availability = hits > 0 ? .chance(hits) : .conditional("Unknown")
        } else if result.tags == [.location], offer == .entering || offer == .transition {
            // Entering-system triggers only check how you arrived (by jump, from which system).
            availability = .guaranteed
        } else if result.tags.contains(.location) {
            availability = result.tags.contains(.random) ? .conditional("Chance; depends on where you are")
                                                         : .conditional("Depends on where you are or arrive from")
        } else if result.tags.contains(.fleetState) {
            availability = .conditional("Depends on your fleet")
        } else {
            availability = .conditional("Depends on something not in the save")
        }

        // Classification
        let file = node.source
        let lowerFile = file.lowercased()
        let folder = file.split(separator: "/").first.map(String.init) ?? file
        let kind: EntryKind
        if offer == .boarding || offer == .assisting { kind = .shipEncounter }
        else if id.contains("Message Buoy") { kind = .observation }
        else if lowerFile.contains("culture conversation") { kind = .scene }
        else if !offerText && enterText { kind = .encounter }
        else { kind = .mission }

        let arrivalDirection = (toOffer.map { referencesPrevious($0) } ?? false)

        func place(_ p: String) -> Place {
            let sys = data.planetSystem[p] ?? ""
            return Place(name: p, system: sys, government: data.government(ofPlanet: p) ?? "?",
                         visited: save.visitedPlanets.contains(p))
        }
        func systemPlace(_ s: String) -> Place {
            Place(name: s, system: s, government: data.systems[s]?.government ?? "?",
                  visited: save.visitedSystems.contains(s))
        }

        let isScene = kind == .scene || kind == .observation || kind == .encounter
        return Finding(
            id: id, missionName: name, faction: faction(folder: folder, file: lowerFile),
            kind: kind, offerType: offer, availability: availability,
            thread: threads.role(of: id, isScene: isScene), repeatable: repeatCount != 1,
            planets: planets.map(place), systems: systems.map(systemPlace), shipGovernments: shipGovs,
            dependsOnArrivalDirection: arrivalDirection, sourceFile: file)
    }

    private static func referencesPrevious(_ node: DataNode) -> Bool {
        for c in node.children {
            if c.tokens.contains(where: { $0.hasPrefix("previous system") }) { return true }
            if referencesPrevious(c) { return true }
        }
        return false
    }

    private static let folderNames: [String: String] = [
        "avgi": "Avgi", "coalition": "Coalition", "drak": "Drak", "gegno": "Gegno", "hai": "Hai",
        "human": "Human space", "incipias": "Incipias", "kahet": "Ka'het", "korath": "Korath",
        "sheragi": "Sheragi", "successors": "Successors", "wanderer": "Wanderers", "quarg": "Quarg",
        "remnant": "Remnant", "pug": "Pug", "rulei": "Rulei", "bunrodea": "Bunrodea", "iije": "Iije",
        "vyrmeid": "Vyrmeid",
    ]

    static func faction(folder: String, file: String) -> String {
        if file.contains("lunarium") { return "Coalition / Lunarium" }
        if file.contains("unfettered") { return "Hai / Unfettered" }
        if folder == "human" {
            if file.contains("deep") { return "Deep" }
            if file.contains("free worlds") { return "Free Worlds" }
        }
        if let n = folderNames[folder] { return n }
        if folder.hasSuffix(".txt") { return "General" }
        return folder.prefix(1).uppercased() + folder.dropFirst()
    }
}
