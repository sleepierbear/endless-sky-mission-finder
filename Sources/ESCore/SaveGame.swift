import Foundation

public struct ShipRecord {
    public var model: String
    public var name: String = ""
    public var parked = false
    public var category: String?
    public var baseAttributes: [String: Double] = [:]
    public var outfits: [String: Int] = [:]
    public var cargoOutfits: [String: Int] = [:]
    public var crew = 0
}

public struct GameDate: Equatable, Sendable {
    public var day: Int, month: Int, year: Int

    private static let monthDays = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]

    /// Same arithmetic as Date::DaysSinceEpoch in the game.
    public var daysSinceEpoch: Int {
        var r = day + Self.monthDays[max(0, min(11, month - 1))]
        if month > 2, year % 4 == 0, year % 100 != 0 || year % 400 == 0 { r += 1 }
        var y = year - 1
        r += 146097 * (y / 400); y %= 400
        r += 36524 * (y / 100); y %= 100
        r += 1461 * (y / 4); y %= 4
        r += 365 * y
        return r
    }

    public var description: String { "\(day)/\(month)/\(year)" }
}

/// The parts of a pilot's save file that decide which missions can be offered.
public final class SaveGame {
    public private(set) var pilotName = ""
    public private(set) var date = GameDate(day: 1, month: 1, year: 3013)
    public private(set) var startDate: GameDate?
    public private(set) var currentSystem = ""
    public private(set) var currentPlanet = ""
    public private(set) var conditions: [String: Int64] = [:]
    public private(set) var visitedSystems: Set<String> = []
    public private(set) var visitedPlanets: Set<String> = []
    public private(set) var licenses: Set<String> = []
    public private(set) var reputation: [String: Double] = [:]
    public private(set) var credits: Int64 = 0
    public private(set) var plugins: Set<String> = []
    public private(set) var ships: [ShipRecord] = []
    public private(set) var storage: [String: Int] = [:]
    public private(set) var changes: [DataNode] = []

    public init(url: URL) throws {
        let nodes = try DataFile.parse(url: url, source: url.lastPathComponent)
        for n in nodes { read(n) }
    }

    public var activeShips: [ShipRecord] { ships.filter { !$0.parked } }
    public var flagship: ShipRecord? { activeShips.first }

    private static func count(_ n: DataNode) -> Int {
        n.token(1).flatMap { Int(Double($0) ?? 1) } ?? 1
    }

    private func read(_ n: DataNode) {
        guard let key = n.token(0) else { return }
        switch key {
        case "pilot":
            pilotName = n.tokens.dropFirst().joined(separator: " ")
        case "date":
            if n.size >= 4, let d = Int(n.tokens[1]), let m = Int(n.tokens[2]), let y = Int(n.tokens[3]) {
                date = GameDate(day: d, month: m, year: y)
            }
        case "system": currentSystem = n.token(1) ?? ""
        case "planet": currentPlanet = n.token(1) ?? ""
        case "conditions":
            for c in n.children {
                var v: Int64 = 1
                if let t = c.token(1), let d = Double(t) { v = Int64(d) }
                conditions[c.tokens[0]] = v
            }
        case "visited": if let s = n.token(1) { visitedSystems.insert(s) }
        case "visited planet": if let p = n.token(1) { visitedPlanets.insert(p) }
        case "licenses": licenses.formUnion(n.children.map { $0.tokens[0] })
        case "reputation with":
            for c in n.children { reputation[c.tokens[0]] = c.token(1).flatMap(Double.init) ?? 0 }
        case "account":
            for c in n.children where c.token(0) == "credits" {
                credits = c.token(1).flatMap { Int64($0) ?? Int64(Double($0) ?? 0) } ?? 0
            }
        case "plugins": plugins.formUnion(n.children.map { $0.tokens[0] })
        case "start":
            for c in n.children where c.token(0) == "date" && c.size >= 4 {
                if let d = Int(c.tokens[1]), let m = Int(c.tokens[2]), let y = Int(c.tokens[3]) {
                    startDate = GameDate(day: d, month: m, year: y)
                }
            }
        case "changes": changes = n.children
        case "ship": ships.append(readShip(n))
        case "storage":
            for planet in n.children {
                for cargo in planet.children where cargo.token(0) == "cargo" {
                    for group in cargo.children where group.token(0) == "outfits" {
                        for o in group.children { storage[o.tokens[0], default: 0] += Self.count(o) }
                    }
                }
            }
        default: break
        }
    }

    private func readShip(_ n: DataNode) -> ShipRecord {
        var s = ShipRecord(model: n.token(1) ?? "")
        for c in n.children {
            switch c.token(0) {
            case "name": s.name = c.token(1) ?? ""
            case "parked": s.parked = true
            case "crew": s.crew = c.token(1).flatMap(Int.init) ?? 0
            case "attributes":
                for a in c.children {
                    if a.token(0) == "category" { s.category = a.token(1) }
                    else if let v = a.token(1).flatMap(Double.init) { s.baseAttributes[a.tokens[0]] = v }
                }
            case "outfits":
                for o in c.children { s.outfits[o.tokens[0], default: 0] += Self.count(o) }
            case "cargo":
                for g in c.children where g.token(0) == "outfits" {
                    for o in g.children { s.cargoOutfits[o.tokens[0], default: 0] += Self.count(o) }
                }
            default: break
            }
        }
        return s
    }
}
