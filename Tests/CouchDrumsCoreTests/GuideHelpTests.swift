import XCTest
@testable import CouchDrumsCore

final class GuideHelpTests: XCTestCase {
    func testHelpWaitsForASilentGuideAndAnyTapClearsIt() {
        var help = GuideHelp(at: 10)
        XCTAssertNil(help.advice(at: 15.9, threshold: 0.018))
        XCTAssertEqual(help.advice(at: 16, threshold: 0.018), .softer)
        help.tap(at: 16.5)
        XCTAssertNil(help.advice(at: 22, threshold: 0.018))
        XCTAssertEqual(help.advice(at: 22.5, threshold: 0.018), .softer)
    }

    func testTheStepIsOfferedOnlyDownToTheTestedLevel() {
        XCTAssertEqual(GuideHelp.softer(than: 0.018), 0.009)
        XCTAssertEqual(GuideHelp.softer(than: 0.036), 0.018)
        XCTAssertNil(GuideHelp.softer(than: 0.0127))
        XCTAssertNil(GuideHelp.softer(than: 0.009))
        // The Settings slider stores a rounded value for the default.
        var setup = Setup.tablePair
        setup.sensitivity = setup.sensitivity
        XCTAssertNotNil(GuideHelp.softer(than: setup.threshold))
    }

    func testAfterTheStepItListensAndThenSuggestsTheMic() {
        var help = GuideHelp(at: 0)
        help.raise(at: 7)
        XCTAssertEqual(help.advice(at: 7.1, threshold: 0.009), .listening)
        XCTAssertEqual(help.advice(at: 13, threshold: 0.009), .closer)
        help.tap(at: 14)
        XCTAssertNil(help.advice(at: 14.1, threshold: 0.009))
    }

    func testTimingEvidenceSurvivesTheStepButNotOtherChanges() {
        var setup = Setup.tablePair
        var timing = GuideTiming(setup: setup)
        XCTAssertEqual(timing?.describes(setup), true)
        setup.threshold = 0.009
        XCTAssertEqual(timing?.describes(setup), false)
        timing?.adopt(threshold: 0.009)
        XCTAssertEqual(timing?.describes(setup), true)
        setup.zones[0].points[0].x += 0.01
        XCTAssertEqual(timing?.describes(setup), false)
    }
}
