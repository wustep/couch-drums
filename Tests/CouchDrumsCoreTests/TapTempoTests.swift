import XCTest

@testable import CouchDrumsCore

final class TapTempoTests: XCTestCase {
    func testFirstPairAndRoundedTempo() {
        var tempo = TapTempo()
        XCTAssertEqual(tempo.count, 0)
        XCTAssertNil(tempo.tap(at: 18))
        XCTAssertEqual(tempo.count, 1)
        XCTAssertEqual(tempo.tap(at: 18.487), 123)
        XCTAssertEqual(tempo.count, 2)
    }

    func testEndpointsAllowSmallTimingErrors() {
        for (gap, expected) in [(0.19, 300), (0.2, 300), (2.0, 30), (2.05, 30)] {
            var tempo = TapTempo()
            XCTAssertNil(tempo.tap(at: 50_000))
            for i in 1...6 {
                XCTAssertEqual(tempo.tap(at: 50_000 + Double(i) * gap), expected)
            }
            XCTAssertEqual(tempo.count, 7)
        }
    }

    func testIgnoredTapsLeaveTheLastBeatAndCountAlone() {
        var tempo = TapTempo()
        XCTAssertNil(tempo.tap(at: .nan))
        XCTAssertEqual(tempo.count, 0)
        XCTAssertNil(tempo.tap(at: 1))
        for time in [Double.nan, .infinity, -.infinity, 0.9, 1, 1.09] {
            XCTAssertNil(tempo.tap(at: time))
            XCTAssertEqual(tempo.count, 1)
        }
        XCTAssertEqual(tempo.tap(at: 1.5), 120)
        XCTAssertNil(tempo.tap(at: 1.6))
        XCTAssertEqual(tempo.tap(at: 2), 120)
        XCTAssertEqual(tempo.count, 3)
    }

    func testMissedBeatAndStrayTapDoNotChangeAnEstablishedTempo() {
        var tempo = TapTempo()
        XCTAssertNil(tempo.tap(at: 0))
        for time in [0.5, 1, 1.5, 2, 2.5, 3.5, 4, 4.5, 5, 5.25, 5.5, 6] {
            XCTAssertEqual(tempo.tap(at: time), 120)
        }
    }

    func testThreeNewIntervalsChangeTheTempoInEitherDirection() {
        var tempo = TapTempo()
        for time in [0.0, 0.5, 1, 1.5, 2, 2.5, 3.5, 4.5] { _ = tempo.tap(at: time) }
        XCTAssertEqual(tempo.tap(at: 5.5), 60)
        for time in [5.75, 6] { _ = tempo.tap(at: time) }
        XCTAssertEqual(tempo.tap(at: 6.25), 240)
    }

    func testPauseClearsHistoryAndSlowTempoSurvivesAMissedBeat() {
        var tempo = TapTempo()
        for time in [0.0, 0.5, 1, 1.5] { _ = tempo.tap(at: time) }
        XCTAssertNil(tempo.tap(at: 4.5))
        XCTAssertEqual(tempo.count, 1)
        XCTAssertEqual(tempo.tap(at: 6.5), 30)
        XCTAssertEqual(tempo.tap(at: 10.5), 30)
        XCTAssertEqual(tempo.count, 3)
        XCTAssertNil(tempo.tap(at: 16))
        XCTAssertEqual(tempo.count, 1)
        XCTAssertEqual(tempo.tap(at: 16.4), 150)
    }
}
