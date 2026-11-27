import ESCore
import Foundation

// Command-line front end for the same engine the app uses.
// usage: es-missions [--data <folder>]... [--save <file>] [--json] [--names]

var dataDirs: [URL] = []
var saveURL: URL?
var asJSON = false
var showNames = false

var args = CommandLine.arguments.dropFirst()
while let a = args.popFirst() {
    switch a {
    case "--data": if let p = args.popFirst() { dataDirs.append(URL(fileURLWithPath: p)) }
    case "--save": if let p = args.popFirst() { saveURL = URL(fileURLWithPath: p) }
    case "--json": asJSON = true
    case "--names": showNames = true
    case "-h", "--help":
        print("usage: es-missions [--data <folder>]... [--save <file>] [--json] [--names]")
        print("With no --data/--save, the installed game and the most recent save are used.")
        exit(0)
    default:
        FileHandle.standardError.write("unknown argument \(a)\n".data(using: .utf8)!)
        exit(2)
    }
}

if dataDirs.isEmpty { dataDirs = GamePaths.detectDataDirectories(pluginsFor: saveURL) }
if saveURL == nil { saveURL = GamePaths.mostRecentSave() }
guard !dataDirs.isEmpty, let save = saveURL else {
    FileHandle.standardError.write("Could not find the game data or a save file; pass --data and --save.\n".data(using: .utf8)!)
    exit(1)
}

do {
    let result = try Analyzer.run(dataDirectories: dataDirs, save: save)
    if asJSON {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        FileHandle.standardOutput.write(try enc.encode(result.findings))
    } else {
        print("\(result.pilotName): \(result.findings.count) unseen entries")
        for f in result.findings {
            let name = showNames ? "  [\(f.missionName)]" : ""
            print("\(f.faction) | \(f.thread.rawValue) | \(f.kind.rawValue) | \(f.offerType.rawValue) | \(f.availabilityText) | \(f.whereText)\(name)")
        }
    }
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}
