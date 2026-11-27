import Foundation

/// Why a condition's value could not be known for certain from the save file.
public enum Uncertainty: String, Codable, Hashable, Comparable, Sendable {
    /// The game rolls `random` (0-99) each time it checks.
    case random
    /// Depends on where you are or how you arrived (flagship system, previous system...).
    case location
    /// Depends on fleet state the save doesn't fully describe.
    case fleetState
    /// A condition this tool does not model.
    case unknown

    public static func < (a: Uncertainty, b: Uncertainty) -> Bool { a.rawValue < b.rawValue }
}

/// A condition value that may be unknown, plus the reasons it is uncertain.
struct Value {
    var v: Int64?
    var tags: Set<Uncertainty>
    /// True when a fleet-derived value fed into this result.
    var usedFleet: Bool

    static func known(_ v: Int64, fleet: Bool = false) -> Value { Value(v: v, tags: [], usedFleet: fleet) }
    static func unknown(_ t: Uncertainty) -> Value { Value(v: nil, tags: [t], usedFleet: false) }
}

/// Derived numbers about the player's active fleet.
struct FleetStats {
    var cargoAttraction: Double = 0
    var deterrence: Double = 0

    init(save: SaveGame, data: GameData) {
        for ship in save.activeShips {
            let cargo = Fleet.attribute(ship, "cargo space", data: data)
            cargoAttraction += max(0, 0.4 * cargo.squareRoot() - 1.8)
            deterrence += Fleet.deterrence(ship, data: data)
        }
    }
}

enum Fleet {
    static func attribute(_ ship: ShipRecord, _ key: String, data: GameData, baseOnly: Bool = false) -> Double {
        var v = ship.baseAttributes[key] ?? 0
        if !baseOnly {
            for (o, n) in ship.outfits { v += (data.outfits[o]?.attributes[key] ?? 0) * Double(n) }
        }
        return v
    }

    /// Ship::CalculateDeterrence. Heat capacity is not modelled, so relative heat damage is ignored.
    static func deterrence(_ ship: ShipRecord, data: GameData) -> Double {
        let shields = attribute(ship, "shields", data: data)
        let hull = attribute(ship, "hull", data: data)
        let energy = attribute(ship, "energy capacity", data: data)
        let fuel = attribute(ship, "fuel capacity", data: data)
        var total = 0.0
        for (o, n) in ship.outfits {
            guard let w = data.outfits[o]?.weapon else { continue }
            let shieldF = w.get("shield damage") + w.get("relative shield damage") * shields + w.get("discharge damage") * 100
            let hullF = w.get("hull damage") + w.get("relative hull damage") * hull + w.get("corrosion damage") * 100
            let energyF = w.get("energy damage") + w.get("relative energy damage") * energy + w.get("ion damage") * 100
            let heatF = w.get("heat damage") + w.get("burn damage") * 100
            let fuelF = w.get("fuel damage") + w.get("relative fuel damage") * fuel + w.get("leak damage") * 100
            let other = (w.get("scrambling damage") + w.get("slowing damage") + w.get("disruption damage")) * 100
            let strength = shieldF + hullF + 0.2 * (energyF + heatF + fuelF + other)
            total += 0.12 * strength / w.reload * Double(n)
        }
        return total
    }
}

/// Looks up condition values the way the game's ConditionsStore and PlayerInfo providers do.
final class ConditionContext {
    let save: SaveGame
    let data: GameData
    let fleet: FleetStats
    var randomOverride: Int64?
    /// When set, fleet-derived values are reported as unknown (used to tell
    /// "blocked by your fleet" apart from "not available").
    var hideFleet = false

    init(save: SaveGame, data: GameData) {
        self.save = save
        self.data = data
        self.fleet = FleetStats(save: save, data: data)
    }

    /// Fleet-wide measures (firepower, cargo appeal, capacity). Only these count as
    /// "blocked by your fleet": a mission that needs one particular ship or outfit isn't.
    private func aggregate(_ v: Double) -> Value {
        hideFleet ? .unknown(.fleetState) : .known(Int64(v), fleet: true)
    }

    /// Specific ships, outfits and attributes the player owns.
    private func fleetValue(_ v: Double) -> Value { .known(Int64(v)) }

    private func fleetValue(_ v: Int) -> Value { .known(Int64(v)) }

    func get(_ name: String) -> Value {
        if let v = save.conditions[name] { return .known(v) }
        func after(_ p: String) -> String? { name.hasPrefix(p) ? String(name.dropFirst(p.count)) : nil }

        switch name {
        case "random": return randomOverride.map { .known($0) } ?? .unknown(.random)
        case "day": return .known(Int64(save.date.day))
        case "month": return .known(Int64(save.date.month))
        case "year": return .known(Int64(save.date.year))
        case "days since epoch": return .known(Int64(save.date.daysSinceEpoch))
        case "days since start":
            guard let s = save.startDate else { return .unknown(.unknown) }
            return .known(Int64(save.date.daysSinceEpoch - s.daysSinceEpoch))
        case "credits", "net worth": return .known(save.credits)
        case "unpaid mortgages", "unpaid fines", "unpaid debts", "unpaid salaries", "unpaid maintenance":
            return .known(0)
        case "total ships": return fleetValue(save.activeShips.count)
        case "total ships (all)": return fleetValue(save.ships.count)
        case "cargo space":
            return aggregate(save.activeShips.reduce(0) { $0 + Fleet.attribute($1, "cargo space", data: data) })
        case "passenger space":
            return aggregate(save.activeShips.reduce(0) {
                $0 + Fleet.attribute($1, "bunks", data: data) - Double($1.crew)
            })
        case "cargo attractiveness": return aggregate(fleet.cargoAttraction)
        case "armament deterrence": return aggregate(fleet.deterrence)
        case "pirate attraction": return aggregate(fleet.cargoAttraction - fleet.deterrence)
        default: break
        }

        if name.hasPrefix("roll: ") { return .unknown(.random) }
        if let l = after("license: ") { return .known(save.licenses.contains(l) ? 1 : 0) }
        if let g = after("reputation: ") { return .known(Int64(save.reputation[g] ?? 0)) }
        if let s = after("visited system: ") { return .known(save.visitedSystems.contains(s) ? 1 : 0) }
        if let p = after("visited planet: ") { return .known(save.visitedPlanets.contains(p) ? 1 : 0) }
        if let p = after("installed plugin: ") { return .known(save.plugins.contains(p) ? 1 : 0) }
        if let c = after("ships: ") { return fleetValue(save.activeShips.filter { $0.category == c }.count) }
        if let c = after("ships (all): ") { return fleetValue(save.ships.filter { $0.category == c }.count) }
        if let m = after("ship model: ") { return fleetValue(save.activeShips.filter { $0.model == m }.count) }
        if let m = after("ship model (all): ") { return fleetValue(save.ships.filter { $0.model == m }.count) }
        if let m = after("flagship model: ") { return fleetValue(save.flagship?.model == m ? 1 : 0) }
        if let v = outfitCondition(name) { return v }
        if let v = attributeCondition(name) { return v }

        let locationPrefixes = ["flagship planet", "flagship system", "previous system", "previous planet",
                                "entered system by", "hyperjumps to", "landing access", "raid chance"]
        if name == "flagship landed" || locationPrefixes.contains(where: { name.hasPrefix($0) }) {
            return .unknown(.location)
        }
        let fleetNames: Set<String> = ["flagship crew", "flagship required crew", "flagship bunks", "flagship disabled",
                                       "flagship bays", "flagship bays free", "flagship mass", "flagship shields",
                                       "flagship hull", "flagship fuel", "flagship: cargo space",
                                       "flagship: passenger space", "flagship: cargo space free",
                                       "flagship: passenger space free", "cargo space free", "passenger space free",
                                       "max escort count", "max escort crew", "admin cap", "flagship strength",
                                       "player strength", "credit score"]
        if fleetNames.contains(name) || name.hasPrefix("flagship bays: ") || name.hasPrefix("flagship bays free: ")
            || name.hasPrefix("salary: ") || name.hasPrefix("tribute: ") {
            return .unknown(.fleetState)
        }
        let unknownPrefixes = ["person destroyed: ", "gamerule: ", "global: ", "scheduled event: ", "weekday: ",
                               "enemy: ", "pilot: ", "name: ", "first name: ", "last name: ", "original "]
        if unknownPrefixes.contains(where: { name.hasPrefix($0) })
            || name == "days since year start" || name == "days until year end" {
            return .unknown(.unknown)
        }
        // An ordinary stored condition that has never been set.
        return .known(0)
    }

    private func outfitCondition(_ name: String) -> Value? {
        guard name.hasPrefix("outfit") else { return nil }
        var scope: String?
        var outfit: String
        if name.hasPrefix("outfit: ") {
            outfit = String(name.dropFirst("outfit: ".count))
        } else if name.hasPrefix("outfit ("), let close = name.firstIndex(of: ")") {
            let s = name.index(name.startIndex, offsetBy: 8)
            scope = String(name[s..<close])
            let rest = name[name.index(after: close)...]
            guard rest.hasPrefix(": ") else { return nil }
            outfit = String(rest.dropFirst(2))
        } else {
            return nil
        }
        let active = save.activeShips
        let installed = active.reduce(0) { $0 + ($1.outfits[outfit] ?? 0) }
        let cargo = active.reduce(0) { $0 + ($1.cargoOutfits[outfit] ?? 0) }
        let allInstalled = save.ships.reduce(0) { $0 + ($1.outfits[outfit] ?? 0) }
        let allCargo = save.ships.reduce(0) { $0 + ($1.cargoOutfits[outfit] ?? 0) }
        let stored = save.storage[outfit] ?? 0
        let v: Int
        switch scope {
        case nil, "removable": v = installed + cargo + stored
        case "all": v = allInstalled + allCargo + stored
        case "installed": v = installed
        case "all installed": v = allInstalled
        case "flagship installed": v = save.flagship?.outfits[outfit] ?? 0
        case "cargo", "all cargo", "flagship cargo": v = cargo
        case "storage", "all storage": v = stored
        case "parked": v = save.ships.filter { $0.parked }.reduce(0) { $0 + ($1.outfits[outfit] ?? 0) }
        default: return .unknown(.fleetState)
        }
        return fleetValue(v)
    }

    private func attributeCondition(_ name: String) -> Value? {
        // (flagship|ship) [base ]attribute[ (all|parked)]: <attribute>
        let parts = name.components(separatedBy: ": ")
        guard parts.count >= 2 else { return nil }
        let head = parts[0]
        let attr = parts.dropFirst().joined(separator: ": ")
        let pool: [ShipRecord]
        let base: Bool
        switch head {
        case "flagship attribute": pool = save.flagship.map { [$0] } ?? []; base = false
        case "flagship base attribute": pool = save.flagship.map { [$0] } ?? []; base = true
        case "ship attribute": pool = save.activeShips; base = false
        case "ship base attribute": pool = save.activeShips; base = true
        case "ship attribute (all)": pool = save.ships; base = false
        case "ship base attribute (all)": pool = save.ships; base = true
        case "ship attribute (parked)": pool = save.ships.filter { $0.parked }; base = false
        case "ship base attribute (parked)": pool = save.ships.filter { $0.parked }; base = true
        default: return nil
        }
        return fleetValue(pool.reduce(0) { $0 + Fleet.attribute($1, attr, data: data, baseOnly: base) })
    }
}

/// Three-valued evaluation of Endless Sky condition sets.
struct ConditionEvaluator {
    let context: ConditionContext

    private static let precedence: [String: Int] = [
        "*": 4, "/": 4, "%": 4, "+": 3, "-": 3,
        "==": 2, "!=": 2, "<": 2, ">": 2, "<=": 2, ">=": 2,
        "and": 1, "or": 1,
    ]

    private static func isNumber(_ t: String) -> Bool { Double(t) != nil && t.first.map { $0.isNumber || $0 == "-" || $0 == "." } == true }

    static func combine(_ op: String, _ a: Value, _ b: Value) -> Value {
        let tags = a.tags.union(b.tags)
        let fleet = a.usedFleet || b.usedFleet
        switch op {
        case "and":
            if a.v == 0 { return Value(v: 0, tags: a.tags, usedFleet: a.usedFleet) }
            if b.v == 0 { return Value(v: 0, tags: b.tags, usedFleet: b.usedFleet) }
            guard let av = a.v, b.v != nil else { return Value(v: nil, tags: tags, usedFleet: fleet) }
            return Value(v: av, tags: tags, usedFleet: fleet)
        case "or":
            if let av = a.v, av != 0 { return Value(v: av, tags: a.tags, usedFleet: a.usedFleet) }
            if let bv = b.v, bv != 0 { return Value(v: bv, tags: b.tags, usedFleet: b.usedFleet) }
            if a.v == nil || b.v == nil { return Value(v: nil, tags: tags, usedFleet: fleet) }
            return Value(v: 0, tags: tags, usedFleet: fleet)
        default:
            guard let x = a.v, let y = b.v else { return Value(v: nil, tags: tags, usedFleet: fleet) }
            let r: Int64
            switch op {
            case "+": r = x &+ y
            case "-": r = x &- y
            case "*": r = x &* y
            case "/": r = y == 0 ? 0 : x / y
            case "%": r = y == 0 ? 0 : x % y
            case "==": r = x == y ? 1 : 0
            case "!=": r = x != y ? 1 : 0
            case "<": r = x < y ? 1 : 0
            case ">": r = x > y ? 1 : 0
            case "<=": r = x <= y ? 1 : 0
            case ">=": r = x >= y ? 1 : 0
            default: return Value(v: nil, tags: tags.union([.unknown]), usedFleet: fleet)
            }
            return Value(v: r, tags: tags, usedFleet: fleet)
        }
    }

    func expression(_ tokens: [String]) -> Value {
        var pos = 0

        func primary() -> Value {
            guard pos < tokens.count else { return .unknown(.unknown) }
            let t = tokens[pos]
            if t == "(" {
                pos += 1
                let v = expr(0)
                if pos < tokens.count, tokens[pos] == ")" { pos += 1 }
                return v
            }
            if (t == "min" || t == "max"), pos + 1 < tokens.count, tokens[pos + 1] == "(" {
                pos += 2
                var vals = [expr(0)]
                while pos < tokens.count, tokens[pos] == "," { pos += 1; vals.append(expr(0)) }
                if pos < tokens.count, tokens[pos] == ")" { pos += 1 }
                let tags = vals.reduce(into: Set<Uncertainty>()) { $0.formUnion($1.tags) }
                let fleet = vals.contains { $0.usedFleet }
                let known = vals.compactMap(\.v)
                guard known.count == vals.count else { return Value(v: nil, tags: tags, usedFleet: fleet) }
                return Value(v: t == "min" ? known.min() : known.max(), tags: tags, usedFleet: fleet)
            }
            pos += 1
            if Self.isNumber(t), let d = Double(t) { return .known(Int64(d)) }
            return context.get(t)
        }

        func expr(_ minPrecedence: Int) -> Value {
            var left = primary()
            while pos < tokens.count, let p = Self.precedence[tokens[pos]], p > minPrecedence {
                let op = tokens[pos]
                pos += 1
                let right = expr(p)
                left = Self.combine(op, left, right)
            }
            return left
        }

        return expr(0)
    }

    func line(_ node: DataNode) -> Value {
        let k = node.tokens[0]
        if node.size == 1, k == "and" || k == "or" {
            var result: Value?
            for c in node.children {
                let v = line(c)
                result = result.map { Self.combine(k, $0, v) } ?? v
            }
            return result ?? .known(k == "and" ? 1 : 0)
        }
        if node.size == 1, k == "min" || k == "max" {
            let vals = node.children.map(line)
            let tags = vals.reduce(into: Set<Uncertainty>()) { $0.formUnion($1.tags) }
            let known = vals.compactMap(\.v)
            guard known.count == vals.count, !known.isEmpty else {
                return Value(v: nil, tags: tags, usedFleet: vals.contains { $0.usedFleet })
            }
            return Value(v: k == "min" ? known.min() : known.max(), tags: tags, usedFleet: vals.contains { $0.usedFleet })
        }
        if k == "never" { return .known(0) }
        if k == "has", node.size == 2 { return context.get(node.tokens[1]) }
        if k == "not", node.size == 2 {
            var v = context.get(node.tokens[1])
            v.v = v.v.map { $0 == 0 ? 1 : 0 }
            return v
        }
        return expression(node.tokens)
    }

    /// A top-level condition set: every child line must hold.
    func set(_ node: DataNode) -> Value {
        var result = Value.known(1)
        for c in node.children { result = Self.combine("and", result, line(c)) }
        return result
    }
}
