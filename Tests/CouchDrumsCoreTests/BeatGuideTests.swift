import XCTest

@testable import CouchDrumsCore

final class BeatGuideTests: XCTestCase {
    func testBeatPreferencesStayLocalAndDecodeOldSettings() throws {
        var preferences = StudioPreferences()
        preferences.bpm = 152
        let old = try JSONEncoder().encode(preferences)
        let restored = StudioPreferences.restore(old)
        XCTAssertTrue(restored.showBeatGuide)
        XCTAssertEqual(restored.beatGrid, .quarter)
        preferences.beatGrid = .sixteenth
        preferences.showBeatGuide = false
        XCTAssertEqual(StudioPreferences.restore(try JSONEncoder().encode(preferences)), preferences)
        XCTAssertFalse(preferences.routeDiffers(from: restored))
        preferences.beatGrid = .quarter
        preferences.showBeatGuide = true
        XCTAssertEqual(preferences, restored)
    }

    func testSignedOffsetsAndSubdivisionsAcrossOrigin() {
        XCTAssertEqual(BeatGrid.allCases.map(\.rawValue), [1, 2, 4])
        for grid in BeatGrid.allCases {
            var guide = BeatGuide()
            let step = 0.5 / Double(grid.rawValue)
            for t in [-0.016, 0.024, step - 0.011, 3 * step + 0.007] {
                guide.observe(time: 100 + t, origin: 100, bpm: 120, grid: grid)
            }
            XCTAssertEqual(guide.offsets.count, 4)
            for (actual, expected) in zip(guide.offsets, [-0.016, 0.024, -0.011, 0.007]) {
                XCTAssertEqual(actual, expected, accuracy: 1e-10)
            }
        }
    }

    func testFirstVoiceAnchorsChordAndOutOfOrderHitsDoNotChangeState() {
        var guide = BeatGuide()
        guide.observe(time: 20, origin: 20, bpm: 300, grid: .sixteenth)
        let initial = guide
        for t in [20.0, 20.006, 20.012, 19.75] {
            guide.observe(time: t, origin: 20, bpm: 300, grid: .sixteenth)
        }
        guide.observe(time: 18, origin: 18, bpm: 100, grid: .eighth)
        XCTAssertEqual(guide, initial)
        guide.observe(time: 20.013, origin: 20, bpm: 300, grid: .sixteenth)
        XCTAssertEqual(guide.offsets.count, 2)
        XCTAssertEqual(guide.offsets.last ?? .nan, 0.013, accuracy: 1e-10)
    }

    func testRollingHistoryAndChangesToTempoOrGrid() {
        var guide = BeatGuide()
        for i in 0..<20 {
            guide.observe(time: Double(i) * 1.001, origin: 0, bpm: 60, grid: .quarter)
        }
        XCTAssertEqual(guide.offsets.count, 16)
        for (i, value) in guide.offsets.enumerated() {
            XCTAssertEqual(value, Double(i + 4) / 1000, accuracy: 1e-10)
        }
        guide.observe(time: 20.26, origin: 0, bpm: 60, grid: .eighth)
        XCTAssertEqual(guide.offsets.count, 1)
        XCTAssertEqual(guide.offsets.first ?? .nan, -0.24, accuracy: 1e-10)
        guide.observe(time: 21.26, origin: 0, bpm: 120, grid: .eighth)
        XCTAssertEqual(guide.offsets.count, 1)
        XCTAssertEqual(guide.offsets.first ?? .nan, 0.01, accuracy: 1e-10)
    }

    func testBarPhaseWrapsForLeadInAndLongRuns() {
        for (time, expected) in [(7.75, 3.5), (9.0, 2.0), (10.0, 0.0), (10.5, 1.0), (2010.0, 0.0)] {
            XCTAssertEqual(BeatGuide.position(time: time, origin: 10, bpm: 120), expected, accuracy: 1e-10)
        }
        XCTAssertEqual(BeatGuide.position(time: 3, origin: 1, bpm: 30), 1)
        XCTAssertEqual(BeatGuide.position(time: 4, origin: 0, bpm: 300), 0)
        for t in [-Double.leastNonzeroMagnitude, -1e-15, 1e15, Double.greatestFiniteMagnitude] {
            XCTAssertTrue((0..<4).contains(BeatGuide.position(time: t, origin: 0, bpm: 300)))
        }
    }

    func testInvalidInputsDoNotClearHistoryOrPoisonPhase() {
        var guide = BeatGuide()
        guide.observe(time: 10, origin: 10, bpm: 60, grid: .quarter)
        let initial = guide
        let cases: [(Double, Double, Int)] = [
            (.nan, 0, 60), (11, .infinity, 120), (-.infinity, 1, 60),
            (.greatestFiniteMagnitude, -.greatestFiniteMagnitude, 120),
            (11, 0, 29), (11, 0, 301), (11, 0, .max),
        ]
        for (time, origin, tempo) in cases {
            guide.observe(time: time, origin: origin, bpm: tempo, grid: .eighth)
            XCTAssertEqual(guide, initial)
            XCTAssertEqual(BeatGuide.position(time: time, origin: origin, bpm: tempo), 0)
        }
    }
}
