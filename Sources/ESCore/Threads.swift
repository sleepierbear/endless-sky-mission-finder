import Foundation

/// Links missions that unlock each other, to tell multi-part threads from one-offs.
///
/// Mission B follows mission A when B's `to offer` / `to accept` needs a condition that only a
/// few missions produce (A's own ": done"/": offered"... flags, or a condition or event A sets).
/// Conditions that many missions check (licences, "met the Hai", story milestones) are treated as
/// broad gates, not thread links, and negative checks (`not X`, `X == 0`) are ignored.
struct ThreadGraph {
    private(set) var predecessors: [String: Set<String>] = [:]
    private(set) var successors: [String: Set<String>] = [:]

    private static let flagSuffixes = [": done", ": offered", ": failed", ": declined", ": aborted",
                                       ": active", ": deferred", ": accepted"]
    private static let assignOps: Set<String> = ["=", "+=", "-=", "*=", "/=", "++", "--", "<?=", ">?="]
    private static let syntax: Set<String> = ["has", "not", "and", "or", "never", "(", ")", "<", ">", "<=", ">=",
                                              "==", "!=", "+", "-", "*", "/", "%", "min", "max", ","]
    private static let gateLimit = 8
    private static let producerLimit = 4

    init(data: GameData) {
        var references: [String: Set<String>] = [:]
        var producers: [String: Set<String>] = [:]
        for (id, node) in data.missionNodes where !node.source.contains("_deprecated") {
            var refs = Set<String>()
            for c in node.children where c.starts("to", "offer") || c.starts("to", "accept") {
                Self.collectReferences(c, into: &refs)
            }
            references[id] = refs
            var made = Set(Self.flagSuffixes.map { id + $0 })
            Self.collectProduced(node, data: data, into: &made, depth: 0)
            for p in made { producers[p, default: []].insert(id) }
        }
        var refCount: [String: Int] = [:]
        for refs in references.values { for r in refs { refCount[r, default: 0] += 1 } }
        for (id, refs) in references {
            for r in refs where (refCount[r] ?? 0) <= Self.gateLimit {
                guard var ps = producers[r] else { continue }
                ps.remove(id)
                guard !ps.isEmpty, ps.count <= Self.producerLimit else { continue }
                for p in ps {
                    predecessors[id, default: []].insert(p)
                    successors[p, default: []].insert(id)
                }
            }
        }
    }

    private static func collectReferences(_ node: DataNode, into out: inout Set<String>) {
        for c in node.children {
            if c.tokens[0] == "not" || c.tokens[0] == "never" { continue }
            if c.size == 3, (c.tokens[1] == "==" || c.tokens[1] == "<=") && c.tokens[2] == "0" { continue }
            if c.size == 3, c.tokens[1] == "<", c.tokens[2] == "1" { continue }
            for t in c.tokens where !syntax.contains(t) && Double(t) == nil { out.insert(t) }
            collectReferences(c, into: &out)
        }
    }

    private static func collectProduced(_ node: DataNode, data: GameData, into out: inout Set<String>, depth: Int) {
        guard depth < 12 else { return }
        for c in node.children {
            let k = c.tokens[0]
            if k == "to", let w = c.token(1), ["offer", "accept", "fail", "complete"].contains(w) { continue }
            if (k == "set" || k == "clear"), let name = c.token(1) {
                out.insert(name)
            } else if c.size >= 2, assignOps.contains(c.tokens[1]) {
                out.insert(k)
            } else if k == "event", let e = c.token(1) {
                out.insert("event: " + e)
                if let ev = data.eventNodes[e] { collectProduced(ev, data: data, into: &out, depth: depth + 1) }
            }
            collectProduced(c, data: data, into: &out, depth: depth + 1)
        }
    }

    func role(of id: String, isScene: Bool) -> ThreadRole {
        let preds = (predecessors[id] ?? []).filter { !$0.hasSuffix("Patch") && !$0.hasSuffix(": Trusted") }
        let succs = successors[id] ?? []
        if !succs.isEmpty { return preds.isEmpty ? .starts : .continues }
        if !preds.isEmpty { return isScene ? .storyOneOff : .final }
        return .oneOff
    }
}
