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
        XCTAssertEqual(SetupLibrary.freeName("Starter", in: ["Couch"]), "Starter")
        XCTAssertEqual(SetupLibrary.freeName("Starter", in: ["Starter"]), "Starter 2")
        XCTAssertEqual(SetupLibrary.freeName("Starter", in: ["Starter", "Starter 2"]), "Starter 3")
        XCTAssertEqual(SetupLibrary.freeName("Starter 2", in: ["Starter 2"]), "Starter 3")
        XCTAssertEqual(SetupLibrary.freeName("Studio 54", in: ["Studio 54"]), "Studio 55")
        XCTAssertEqual(SetupLibrary.freeName("7", in: ["7"]), "7 2")
        let huge = "Kit \(Int.max)"
        XCTAssertEqual(SetupLibrary.freeName(huge, in: [huge]), huge + " 2")
    }

    func testDeletingMovesToANeighborAndKeepsTheLastSetup() {
        let all = [Setup.couch, .starter, .desk]
        XCTAssertEqual(SetupLibrary.next(without: all[0].id, in: all)?.id, all[1].id)
        XCTAssertEqual(SetupLibrary.next(without: all[2].id, in: all)?.id, all[1].id)
        XCTAssertNil(SetupLibrary.next(without: all[0].id, in: [all[0]]))
        XCTAssertNil(SetupLibrary.next(without: UUID(), in: all))
    }

    func testSoundsCanBeCopiedAndDeletedButNotTheLastOne() throws {
        var setup = Setup.couch
        let pad = setup.zones[0].id
        setup.sounds[0].channels[pad] = Mix(.ride)
        let original = setup.sound
        setup.duplicateSound()
        XCTAssertEqual(setup.sound.name, original.name + " 2")
        XCTAssertEqual(setup.sound.channels, original.channels)
        XCTAssertNotEqual(setup.sound.id, original.id)
        setup.sounds[setup.activeSound].channels[pad] = Mix(.snare)
        XCTAssertEqual(setup.sounds[0], original)
        try setup.validate()
        setup.deleteSound()
        XCTAssertEqual(setup.sounds.count, Setup.couch.sounds.count)
        XCTAssertEqual(setup.activeSound, setup.sounds.count - 1)
        setup.activeSound = 0
        let next = setup.sounds[1].id
        setup.deleteSound()
        XCTAssertEqual(setup.sound.id, next)
        for _ in 0..<9 { setup.deleteSound() }
        XCTAssertEqual(setup.sounds.count, 1)
        try setup.validate()
    }

    func testASoundNamedAfterItsKitFollowsIt() {
        var setup = Setup.couch
        setup.sounds = [SoundSetting(.metal), SoundSetting(.acoustic)]
        setup.useKit(.felt)
        XCTAssertEqual(setup.sound.name, "Felt")
        setup.useKit(.acoustic)
        XCTAssertEqual(setup.sound.name, "Acoustic 2")
        setup.useKit(.metal)
        XCTAssertEqual(setup.sound.name, "Metal")
        setup.sounds[0].name = "Metal night"
        setup.useKit(.felt)
        XCTAssertEqual(setup.sound.name, "Metal night")
        XCTAssertEqual(setup.sound.kit, .felt)
    }

    /// Replaced audio used to stay in the setup, and went out with every export.
    func testReplacedAudioIsNotKeptOrExported() throws {
        var setup = Setup.couch
        var mix = Mix(.snare)
        mix.sample = "kept"
        setup.samples = ["kept": Data([1]), "replaced": Data([2])]
        setup.sounds[1].channels[setup.zones[0].id] = mix
        setup.dropUnusedSamples()
        XCTAssertEqual(Array(setup.samples.keys), ["kept"])
        try setup.validate()
        setup.activeSound = 1
        setup.deleteSound()
        XCTAssertTrue(setup.samples.isEmpty)
        XCTAssertTrue(try Setup.read(setup.json()).samples.isEmpty)
    }
}
