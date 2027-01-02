import CouchDrumsCore
import XCTest

final class SetupLibraryTests: XCTestCase {
    private func entries(_ setups: [Setup]) throws -> [[String: Any]] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(setups)) as? [[String: Any]])
    }

    func testReadsEverySavedSetup() throws {
        let saved = [Setup.couch, .starter, .desk]
        let library = SetupLibrary.read(try JSONEncoder().encode(saved))
        XCTAssertEqual(library.setups, saved)
        XCTAssertTrue(library.complete)
    }

    /// A kit from a newer version, or a value out of range, used to reset the whole library.
    func testOneUnreadableSetupKeepsTheOthers() throws {
        var newer = try entries([.couch, .starter, .desk])
        var sounds = try XCTUnwrap(newer[1]["sounds"] as? [[String: Any]])
        sounds[0]["kit"] = "from-the-future"
        newer[1]["sounds"] = sounds
        var outside = try entries([.couch, .starter, .desk])
        outside[1]["bleedDelay"] = 9
        for file in [newer, outside] {
            let library = SetupLibrary.read(try JSONSerialization.data(withJSONObject: file))
            XCTAssertEqual(library.setups.map(\.name), ["Couch", Setup.desk.name])
            XCTAssertFalse(library.complete)
        }
    }

    func testABrokenFileIsNotAnEmptyLibrary() {
        for text in ["", "{}", "[{\"name\":"] {
            let library = SetupLibrary.read(Data(text.utf8))
            XCTAssertTrue(library.setups.isEmpty)
            XCTAssertFalse(library.complete)
        }
        XCTAssertTrue(SetupLibrary.read(Data("[]".utf8)).complete)
    }

    /// The widest results the speaker check and the camera lag can save.
    func testMeasuredValuesCanBeLoadedAgain() throws {
        var setup = Setup.couch
        setup.bleedDelay = 0.226
        setup.bleedGain = 2
        setup.threshold = GuideHelp.quietest
        setup.lag = 0.32
        XCTAssertTrue(SetupLibrary.read(try JSONEncoder().encode([setup])).complete)
    }

    func testNewSetupsGetAFreeName() {
        func named(_ names: String...) -> [Setup] {
            names.map { var setup = Setup.starter; setup.name = $0; return setup }
        }
        XCTAssertEqual(SetupLibrary.freeName("Starter", in: named("Couch")), "Starter")
        XCTAssertEqual(SetupLibrary.freeName("Starter", in: named("Starter")), "Starter 2")
        XCTAssertEqual(SetupLibrary.freeName("Starter", in: named("Starter", "Starter 2")), "Starter 3")
        XCTAssertEqual(SetupLibrary.freeName("Starter 2", in: named("Starter 2")), "Starter 3")
        XCTAssertEqual(SetupLibrary.freeName("Studio 54", in: named("Studio 54")), "Studio 55")
        XCTAssertEqual(SetupLibrary.freeName("7", in: named("7")), "7 2")
        let huge = "Kit \(Int.max)"
        XCTAssertEqual(SetupLibrary.freeName(huge, in: named(huge)), huge + " 2")
    }

    func testDeletingMovesToANeighborAndKeepsTheLastSetup() {
        let all = [Setup.couch, .starter, .desk]
        XCTAssertEqual(SetupLibrary.next(without: all[0].id, in: all)?.id, all[1].id)
        XCTAssertEqual(SetupLibrary.next(without: all[2].id, in: all)?.id, all[1].id)
        XCTAssertNil(SetupLibrary.next(without: all[0].id, in: [all[0]]))
        XCTAssertNil(SetupLibrary.next(without: UUID(), in: all))
    }
}
