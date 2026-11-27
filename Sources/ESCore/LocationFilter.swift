import Foundation

/// A mission's `source` filter, matched the way the game's LocationFilter does.
struct LocationFilter {
    var planets: Set<String> = []
    var systems: Set<String> = []
    var governments: Set<String> = []
    var attributes: [Set<String>] = []
    var near: (center: String, min: Int, max: Int)?
    var hasDistance = false
    var categories: Set<String> = []
    var hasOutfits = false
    var visited = false
    var visitedPlanet = false
    var notFilters: [LocationFilter] = []
    var neighborFilters: [LocationFilter] = []

    init() {}

    init(node: DataNode) {
        for c in node.children {
            let k = c.tokens[0]
            if k == "not" || k == "neighbor" {
                var sub = LocationFilter()
                if c.size == 1 { sub = LocationFilter(node: c) } else { sub.loadLine(c) }
                if k == "not" { notFilters.append(sub) } else { neighborFilters.append(sub) }
            } else {
                loadLine(c)
            }
        }
    }

    private mutating func loadLine(_ c: DataNode) {
        let isNot = c.tokens[0] == "not" || c.tokens[0] == "neighbor"
        let vi = isNot ? 2 : 1
        guard c.size >= vi else { return }
        let key = c.tokens[vi - 1]
        let values = Array(c.tokens.dropFirst(vi)) + c.children.flatMap(\.tokens)
        switch key {
        case "planet": planets.formUnion(values)
        case "system": systems.formUnion(values)
        case "government": governments.formUnion(values)
        case "attributes": if !values.isEmpty { attributes.append(Set(values)) }
        case "near":
            let args = Array(c.tokens.dropFirst(vi))
            guard let center = args.first else { return }
            var lo = 0, hi = 1
            if args.count == 2 { hi = Int(args[1]) ?? 1 }
            if args.count >= 3 { lo = Int(args[1]) ?? 0; hi = Int(args[2]) ?? 1 }
            near = (center, lo, hi)
        case "distance": hasDistance = true
        case "category": categories.formUnion(values)
        case "outfits": hasOutfits = true
        case "visited":
            visited = true
            if c.token(vi) == "planet" { visitedPlanet = true }
        default: break
        }
    }

    var isEmpty: Bool {
        planets.isEmpty && systems.isEmpty && governments.isEmpty && attributes.isEmpty && near == nil
            && !hasDistance && notFilters.isEmpty && neighborFilters.isEmpty && categories.isEmpty
            && !hasOutfits && !visited
    }

    func matches(system name: String, in data: GameData, save: SaveGame, didPlanet: Bool = false) -> Bool {
        guard let s = data.systems[name], s.defined else { return false }
        if !systems.isEmpty, !systems.contains(name) { return false }
        if visited, !save.visitedSystems.contains(name) { return false }
        if !didPlanet {
            if !governments.isEmpty, !governments.contains(s.government ?? "") { return false }
            for set in attributes {
                var ok = !set.isDisjoint(with: s.attributes)
                for p in s.objects where !ok { ok = !set.isDisjoint(with: data.planets[p]?.attributes ?? []) }
                if !ok { return false }
            }
            for f in notFilters where f.matches(system: name, in: data, save: save) { return false }
        }
        for f in neighborFilters {
            if !s.links.contains(where: { f.matches(system: $0, in: data, save: save) }) { return false }
        }
        if let n = near {
            guard let d = data.distances(from: n.center)[name], d >= n.min, d <= n.max else { return false }
        }
        return true
    }

    func matches(planet name: String, in data: GameData, save: SaveGame) -> Bool {
        guard data.isValidPlanet(name), let p = data.planets[name], let sys = data.planetSystem[name] else { return false }
        if visitedPlanet, !save.visitedPlanets.contains(name) { return false }
        if !categories.isEmpty { return false }
        if !governments.isEmpty, !governments.contains(data.government(ofPlanet: name) ?? "") { return false }
        if !planets.isEmpty, !planets.contains(name) { return false }
        for set in attributes where set.isDisjoint(with: p.attributes) { return false }
        for f in notFilters where f.matches(planet: name, in: data, save: save) { return false }
        // Outfitter stock is not modelled; an "outfits" requirement is treated as met.
        return matches(system: sys, in: data, save: save, didPlanet: true)
    }
}
