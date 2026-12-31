import XCTest

@testable import CouchDrumsCore

final class SetupTests: XCTestCase {
    func testSelfContainedRoundTrip() throws {
        var setup = Setup.couch
        setup.activeSound = 2
        setup.samples["user"] = Data([0, 1, 2])
        var mix = Mix(.crash2)
        mix.sample = "user"
        mix.pan = -1
        mix.tuning = 5.3
        setup.sounds[2].channels["snare"] = mix
        XCTAssertEqual(try Setup.read(setup.json()), setup)
        XCTAssertNil(setup.sounds[0].channels["snare"])
        setup.activeSound = setup.sounds.endIndex
        XCTAssertThrowsError(try Setup.read(setup.json()))
    }
}
