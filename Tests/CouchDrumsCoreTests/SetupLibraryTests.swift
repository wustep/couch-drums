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
}
