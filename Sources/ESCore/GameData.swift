import Foundation

public final class SystemInfo {
    public let name: String
    public var government: String?
    public var attributes: Set<String> = []
    public var links: Set<String> = []
    /// Names of stellar objects in this system (planets, stations, moons).
    public var objects: [String] = []
    public var defined = false
    init(name: String) { self.name = name }
}

public final class PlanetInfo {
    public let name: String
    /// Government override; nil means the system's government applies.
    public var government: String?
    public var attributes: Set<String> = []
    public var hasSpaceport = false
    public var defined = false
    init(name: String) { self.name = name }
}

public struct WeaponStats {
    var values: [String: Double] = [:]
    var reload: Double = 1
    func get(_ key: String) -> Double { values[key] ?? 0 }
}

public struct OutfitInfo {
    public var attributes: [String: Double] = [:]
    public var weapon: WeaponStats?
}

/// Everything the analysis needs from the game's data folder.
public final class GameData {
    public private(set) var missionNodes: [String: DataNode] = [:]
    public private(set) var eventNodes: [String: DataNode] = [:]
    public private(set) var systems: [String: SystemInfo] = [:]
    public private(set) var planets: [String: PlanetInfo] = [:]
    public private(set) var outfits: [String: OutfitInfo] = [:]
    public private(set) var planetSystem: [String: String] = [:]
    private var distanceCache: [String: [String: Int]] = [:]

    public init(dataDirectories: [URL]) throws {
        for dir in dataDirectories {
            let nodes = try DataFile.loadDirectory(dir)
            for node in nodes { load(node) }
        }
        rebuildPlanetSystems()
    }

    private func load(_ node: DataNode) {
        guard let key = node.token(0), let name = node.token(1) else { return }
        switch key {
        case "mission": missionNodes[name] = node
        case "event": eventNodes[name] = node
        case "system": loadSystem(node, reload: systems[name]?.defined == true)
        case "planet": loadPlanet(node, reload: planets[name]?.defined == true)
        case "outfit": loadOutfit(node)
        default: break
        }
    }

    private func system(_ name: String) -> SystemInfo {
        if let s = systems[name] { return s }
        let s = SystemInfo(name: name)
        systems[name] = s
        return s
    }

    private func planet(_ name: String) -> PlanetInfo {
        if let p = planets[name] { return p }
        let p = PlanetInfo(name: name)
        planets[name] = p
        return p
    }

    private static func collectObjects(_ node: DataNode, into out: inout [String]) {
        for c in node.children {
            if c.token(0) == "object" {
                if let n = c.token(1) { out.append(n) }
                collectObjects(c, into: &out)
            } else if c.token(0) == "add", c.token(1) == "object" {
                if let n = c.token(2) { out.append(n) }
                collectObjects(c, into: &out)
            }
        }
    }

    /// Split "add key values" / "remove key values" / "key values".
    private static func split(_ c: DataNode) -> (op: String?, key: String, values: [String]) {
        if let k = c.token(0), k == "add" || k == "remove", c.size >= 2 {
            return (k, c.tokens[1], Array(c.tokens.dropFirst(2)))
        }
        return (nil, c.tokens[0], Array(c.tokens.dropFirst(1)))
    }

    private func loadSystem(_ node: DataNode, reload: Bool) {
        let s = system(node.tokens[1])
        s.defined = true
        var cleared = Set<String>()
        for c in node.children {
            let (op, key, values) = Self.split(c)
            switch key {
            case "government":
                if let v = values.first { s.government = v }
            case "attributes":
                if op == "remove" { s.attributes.subtract(values); continue }
                if op == nil, reload, !cleared.contains(key) { s.attributes = []; cleared.insert(key) }
                s.attributes.formUnion(values)
            case "link":
                if op == "remove" { s.links.subtract(values); continue }
                if op == nil, reload, !cleared.contains(key) { s.links = []; cleared.insert(key) }
                s.links.formUnion(values)
            case "object":
                if op == "remove" {
                    s.objects.removeAll { values.contains($0) }
                    continue
                }
                if op == nil, reload, !cleared.contains(key) { s.objects = []; cleared.insert(key) }
                if let v = values.first { s.objects.append(v) }
                var sub: [String] = []
                Self.collectObjects(c, into: &sub)
                s.objects.append(contentsOf: sub)
            default:
                break
            }
        }
    }

    private func loadPlanet(_ node: DataNode, reload: Bool) {
        let p = planet(node.tokens[1])
        p.defined = true
        var cleared = Set<String>()
        for c in node.children {
            let (op, key, values) = Self.split(c)
            switch key {
            case "government":
                p.government = (op == "remove") ? nil : values.first
            case "attributes":
                if op == "remove" { p.attributes.subtract(values); continue }
                if op == nil, reload, !cleared.contains(key) { p.attributes = []; cleared.insert(key) }
                p.attributes.formUnion(values)
            case "spaceport", "port":
                p.hasSpaceport = (op != "remove")
            default:
                break
            }
        }
    }

    private func loadOutfit(_ node: DataNode) {
        var info = outfits[node.tokens[1]] ?? OutfitInfo()
        for c in node.children {
            guard let k = c.token(0) else { continue }
            if k == "weapon" {
                var w = WeaponStats()
                for wc in c.children {
                    guard let wk = wc.token(0), let v = wc.token(1).flatMap(Double.init) else { continue }
                    if wk == "reload" { w.reload = max(v, 1) } else { w.values[wk] = v }
                }
                info.weapon = w
            } else if let v = c.token(1).flatMap(Double.init) {
                info.attributes[k] = v
            }
        }
        outfits[node.tokens[1]] = info
    }

    /// Apply the galaxy changes recorded in a save file (events that already happened).
    public func apply(changes: [DataNode]) {
        for c in changes {
            guard let k = c.token(0) else { continue }
            switch k {
            case "system" where c.size >= 2: loadSystem(c, reload: true)
            case "planet" where c.size >= 2: loadPlanet(c, reload: true)
            case "link" where c.size >= 3:
                system(c.tokens[1]).links.insert(c.tokens[2])
                system(c.tokens[2]).links.insert(c.tokens[1])
            case "unlink" where c.size >= 3:
                system(c.tokens[1]).links.remove(c.tokens[2])
                system(c.tokens[2]).links.remove(c.tokens[1])
            default: break
            }
        }
        rebuildPlanetSystems()
        distanceCache = [:]
    }

    private func rebuildPlanetSystems() {
        planetSystem = [:]
        for s in systems.values.sorted(by: { $0.name < $1.name }) {
            for p in s.objects where planetSystem[p] == nil { planetSystem[p] = s.name }
        }
    }

    public func government(ofPlanet name: String) -> String? {
        if let g = planets[name]?.government { return g }
        if let sys = planetSystem[name] { return systems[sys]?.government }
        return nil
    }

    public func isValidPlanet(_ name: String) -> Bool {
        planets[name]?.defined == true && planetSystem[name] != nil
    }

    /// Hyperlane jump distances from `center` (no wormholes, no jump drive), as the game's
    /// LocationFilter uses by default.
    public func distances(from center: String) -> [String: Int] {
        if let d = distanceCache[center] { return d }
        var d: [String: Int] = [center: 0]
        var queue = [center]
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            for nb in systems[cur]?.links ?? [] where d[nb] == nil && systems[nb] != nil {
                d[nb] = d[cur]! + 1
                queue.append(nb)
            }
        }
        distanceCache[center] = d
        return d
    }
}
