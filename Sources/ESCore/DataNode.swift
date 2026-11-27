import Foundation

/// One line of an Endless Sky data file, with its indented children.
public final class DataNode {
    public let tokens: [String]
    public internal(set) var children: [DataNode] = []
    /// Path of the file this node came from, relative to the data folder that was loaded.
    public internal(set) var source: String

    init(tokens: [String], source: String) {
        self.tokens = tokens
        self.source = source
    }

    public var size: Int { tokens.count }

    public func token(_ index: Int) -> String? {
        index < tokens.count ? tokens[index] : nil
    }

    /// The first two tokens, for keys such as "to offer" or "on enter".
    func starts(_ a: String, _ b: String) -> Bool {
        tokens.count >= 2 && tokens[0] == a && tokens[1] == b
    }
}

public enum DataFile {
    /// Parse Endless Sky's tab-indented, whitespace-separated token format.
    public static func parse(text: String, source: String) -> [DataNode] {
        let root = DataNode(tokens: [], source: source)
        var stack: [(indent: Int, node: DataNode)] = [(-1, root)]
        text.enumerateLines { line, _ in
            var indent = 0
            var start = line.startIndex
            while start < line.endIndex, line[start] == "\t" || line[start] == " " {
                indent += 1
                start = line.index(after: start)
            }
            if start == line.endIndex || line[start] == "#" { return }
            let toks = tokenize(line[start...])
            if toks.isEmpty { return }
            let node = DataNode(tokens: toks, source: source)
            while let last = stack.last, last.indent >= indent { stack.removeLast() }
            stack.last!.node.children.append(node)
            stack.append((indent, node))
        }
        return root.children
    }

    public static func parse(url: URL, source: String) throws -> [DataNode] {
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        return parse(text: text, source: source)
    }

    static func tokenize(_ line: Substring) -> [String] {
        var tokens: [String] = []
        let chars = Array(line.unicodeScalars)
        var i = 0
        let n = chars.count
        while i < n {
            let c = chars[i]
            if c == " " || c == "\t" { i += 1; continue }
            if c == "#" { break }
            if c == "\"" || c == "`" {
                var j = i + 1
                while j < n, chars[j] != c { j += 1 }
                var s = String.UnicodeScalarView()
                s.append(contentsOf: chars[(i + 1)..<j])
                tokens.append(String(s))
                i = j + 1
            } else {
                var j = i
                while j < n, chars[j] != " ", chars[j] != "\t" { j += 1 }
                var s = String.UnicodeScalarView()
                s.append(contentsOf: chars[i..<j])
                tokens.append(String(s))
                i = j
            }
        }
        return tokens
    }

    /// Load every .txt file under a data folder, in a stable order.
    public static func loadDirectory(_ url: URL) throws -> [DataNode] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }
        var files: [URL] = []
        for case let file as URL in enumerator where file.pathExtension.lowercased() == "txt" {
            files.append(file)
        }
        files.sort { $0.path < $1.path }
        let basePath = url.standardizedFileURL.path
        var nodes: [DataNode] = []
        for file in files {
            var rel = file.standardizedFileURL.path
            if rel.hasPrefix(basePath) { rel = String(rel.dropFirst(basePath.count)) }
            if rel.hasPrefix("/") { rel.removeFirst() }
            nodes.append(contentsOf: try parse(url: file, source: rel))
        }
        return nodes
    }
}
