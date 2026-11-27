@testable import ESCore
import XCTest

/// Builds a tiny galaxy and save on disk, so the tests don't depend on the real game data.
final class Fixture {
    let root: URL
    let dataDir: URL
    let saveURL: URL

    init(data: String, save: String) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mission-finder-tests-\(UUID().uuidString)", isDirectory: true)
        dataDir = root.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir.appendingPathComponent("test"), withIntermediateDirectories: true)
        try data.write(to: dataDir.appendingPathComponent("test/test missions.txt"), atomically: true, encoding: .utf8)
        saveURL = root.appendingPathComponent("Test Pilot.txt")
        try save.write(to: saveURL, atomically: true, encoding: .utf8)
    }

    func run() throws -> [String: Finding] {
        let r = try Analyzer.run(dataDirectories: [dataDir], save: saveURL)
        return Dictionary(uniqueKeysWithValues: r.findings.map { ($0.id, $0) })
    }

    deinit { try? FileManager.default.removeItem(at: root) }
}

/// Three systems in a line (Alpha - Beta - Gamma), one inhabited planet each, plus an outpost
/// with no spaceport.
let galaxy = """
system Alpha
\tgovernment Republic
\tlink Beta
\tobject Home
system Beta
\tgovernment Republic
\tlink Alpha
\tlink Gamma
\tobject Middle
\tobject Outpost
system Gamma
\tgovernment Syndicate
\tlink Beta
\tobject Far

planet Home
\tattributes urban
\tspaceport `A spaceport.`
planet Middle
\tattributes farming
\tspaceport `A spaceport.`
planet Outpost
\tattributes station
planet Far
\tattributes urban
\tspaceport `A spaceport.`

outfit "Test Blaster"
\tcategory Guns
\tweapon
\t\t"shield damage" 50
\t\t"hull damage" 50
\t\treload 1
outfit "Cargo Pod"
\t"cargo space" 400

"""

func save(conditions: [String] = [], visited: [String] = ["Home"], ships: String = "", changes: String = "") -> String {
    var s = """
    pilot Test Pilot
    date 1 1 3015
    system Alpha
    planet Home
    account
    \tcredits 1000000

    """
    if !conditions.isEmpty { s += "conditions\n" + conditions.map { "\t\($0)\n" }.joined() }
    for v in visited { s += "\"visited planet\" \(v)\n" }
    s += "visited Alpha\n"
    s += ships
    if !changes.isEmpty { s += "changes\n" + changes }
    return s
}

let offerText = "\ton offer\n\t\tdialog `Hello.`\n"

final class AnalyzerTests: XCTestCase {
    func testTokenizer() {
        XCTAssertEqual(DataFile.tokenize("a \"b c\" `d \"e\"` f # comment"), ["a", "b c", "d \"e\"", "f"])
        let nodes = DataFile.parse(text: "top\n\tchild 1\n\t\tgrand\n\tchild 2\nnext", source: "x")
        XCTAssertEqual(nodes.count, 2)
        XCTAssertEqual(nodes[0].children.count, 2)
        XCTAssertEqual(nodes[0].children[0].children.first?.tokens, ["grand"])
    }

    func testDaysSinceEpochMatchesGame() {
        XCTAssertEqual(GameDate(day: 1, month: 1, year: 1).daysSinceEpoch, 1)
        XCTAssertEqual(GameDate(day: 1, month: 1, year: 2).daysSinceEpoch, 366)
        // 3016 is a leap year: 1 March is day 61 of the year.
        let feb28 = GameDate(day: 28, month: 2, year: 3016).daysSinceEpoch
        XCTAssertEqual(GameDate(day: 1, month: 3, year: 3016).daysSinceEpoch - feb28, 2)
    }

    func testGuaranteedAndAlreadyOffered() throws {
        let data = galaxy + """
        mission "Ready"
        \tsource Middle
        \tto offer
        \t\thas "intro: done"
        \(offerText)
        mission "Not Yet"
        \tsource Middle
        \tto offer
        \t\thas "something else"
        \(offerText)
        mission "Seen"
        \tsource Middle
        \(offerText)
        """
        let f = try Fixture(data: data, save: save(conditions: ["\"intro: done\"", "\"Seen: offered\""]))
        let r = try f.run()
        XCTAssertEqual(r["Ready"]?.availability, .guaranteed)
        XCTAssertEqual(r["Ready"]?.planets.map(\.name), ["Middle"])
        XCTAssertEqual(r["Ready"]?.planets.first?.visited, false)
        XCTAssertNil(r["Not Yet"])
        XCTAssertNil(r["Seen"])
    }

    func testRandomChance() throws {
        let data = galaxy + """
        mission "Sometimes"
        \tsource Home
        \tto offer
        \t\trandom < 25
        \(offerText)
        """
        let r = try Fixture(data: data, save: save()).run()
        XCTAssertEqual(r["Sometimes"]?.availability, .chance(25))
        XCTAssertEqual(r["Sometimes"]?.availabilityText, "25% chance per visit")
    }

    func testLocationFilterAndSpaceports() throws {
        let data = galaxy + """
        mission "Near Republic"
        \tsource
        \t\tgovernment Republic
        \t\tnear Alpha 1
        \(offerText)
        mission "Landing Anywhere Near"
        \tlanding
        \tsource
        \t\tnear Alpha 1
        \(offerText)
        mission "Urban"
        \tsource
        \t\tattributes urban
        \t\tnot system Alpha
        \(offerText)
        """
        let r = try Fixture(data: data, save: save()).run()
        // Spaceport missions skip the outpost, which has no spaceport.
        XCTAssertEqual(r["Near Republic"]?.planets.map(\.name), ["Home", "Middle"])
        XCTAssertEqual(r["Landing Anywhere Near"]?.planets.map(\.name), ["Home", "Middle", "Outpost"])
        XCTAssertEqual(r["Urban"]?.planets.map(\.name), ["Far"])
    }

    func testSaveChangesAreApplied() throws {
        let data = galaxy + """
        mission "Syndicate Only"
        \tsource
        \t\tgovernment Syndicate
        \(offerText)
        """
        let changes = "\tsystem Beta\n\t\tgovernment Syndicate\n"
        let r = try Fixture(data: data, save: save(changes: changes)).run()
        XCTAssertEqual(r["Syndicate Only"]?.planets.map(\.name), ["Far", "Middle"])
    }

    func testFleetBlocking() throws {
        let data = galaxy + """
        mission "Unarmed Freighter"
        \tsource Home
        \tto offer
        \t\t"armament deterrence" <= 2
        \t\t"cargo attractiveness" >= 6
        \(offerText)
        mission "Needs A Gun"
        \tsource Home
        \tto offer
        \t\t"armament deterrence" > 2
        \(offerText)
        """
        let ship = """
        ship Freighter
        \tname Hauler
        \tattributes
        \t\tcategory "Heavy Freighter"
        \t\t"cargo space" 100
        \toutfits
        \t\t"Test Blaster" 2
        \t\t"Cargo Pod"

        """
        let r = try Fixture(data: data, save: save(ships: ship)).run()
        // Two blasters: 2 x 0.12 x 100 / 1 = 24 deterrence, so the freighter mission is blocked.
        XCTAssertEqual(r["Unarmed Freighter"]?.availability, .blockedByFleet)
        XCTAssertEqual(r["Needs A Gun"]?.availability, .guaranteed)
    }

    func testThreads() throws {
        let data = galaxy + """
        mission "Chain 1"
        \tsource Home
        \(offerText)
        mission "Chain 2"
        \tsource Home
        \tto offer
        \t\thas "Chain 1: done"
        \(offerText)
        mission "Chain 3"
        \tsource Home
        \tto offer
        \t\thas "Chain 2: done"
        \(offerText)
        mission "Loner"
        \tsource Home
        \tto offer
        \t\tnot "Chain 1: offered"
        \(offerText)
        """
        let f = try Fixture(data: data, save: save(conditions: ["\"Chain 1: offered\"", "\"Chain 1: done\""]))
        let r = try f.run()
        XCTAssertEqual(r["Chain 2"]?.thread, .continues)
        XCTAssertNil(r["Chain 3"])
        XCTAssertNil(r["Loner"])

        let fresh = try Fixture(data: data, save: save()).run()
        XCTAssertEqual(fresh["Chain 1"]?.thread, .starts)
        // A negative check ("not Chain 1: offered") is not a thread link.
        XCTAssertEqual(fresh["Loner"]?.thread, .oneOff)
    }

    func testSilentAndJobMissionsAreSkipped() throws {
        let data = galaxy + """
        mission "Silent Trigger"
        \tlanding
        \tsource Home
        \ton offer
        \t\tset "flag"
        \t\tfail
        mission "A Job"
        \tjob
        \tsource Home
        \(offerText)
        mission "Encounter"
        \tsource Home
        \ton enter
        \t\tdialog `Something happens.`
        """
        let r = try Fixture(data: data, save: save()).run()
        XCTAssertNil(r["Silent Trigger"])
        XCTAssertNil(r["A Job"])
        XCTAssertEqual(r["Encounter"]?.kind, .encounter)
    }
}
