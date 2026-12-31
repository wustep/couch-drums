import XCTest

@testable import CouchDrumsCore

final class PairTimingTests: XCTestCase {
    // Store the right pad first, then prompt the left pad first.
    private let setup = Setup(name: "Pair", zones: [Setup.desk.zones[2], Setup.desk.zones[0]])
    private let start = 42.0

    func testTablePairTemplateIsTwoIndependentUnassistedPads() throws {
        let table = Setup.tablePair
        try table.validate()
        XCTAssertTrue(PairTimingTrial.supports(table))
        XCTAssertEqual(Set(table.zones.map(\.id)).count, 2)
        XCTAssertNotEqual(Setup.tablePair.id, table.id)
        let data = try JSONEncoder().encode(table)
        XCTAssertEqual(try JSONDecoder().decode(Setup.self, from: data), table)
    }

    private var pair: GuidedPattern {
        GuidedPattern(alternating: setup.zones[1], and: setup.zones[0])!
    }
    private var reversed: [Hit] {
        pair.prompts.enumerated().map { i, cue in
            // The first tap sits exactly on the inclusive upper window edge.
            Hit(cue.time + (i == 0 ? pair.radius : 0.12), setup.zones[i % 2].id, 80)
        }
    }

    // Votes are relative to the actual tap, well after the displayed cue.
    private func history(_ agrees: (Int, Int) -> Bool = { _, back in back == 2 }) -> PairMotionHistory {
        var frames = PairMotionHistory()
        for (i, hit) in reversed.enumerated() {
            for back in (0...4).reversed() {
                let time = start + hit.time - 0.002 - Double(back) * 0.02
                let side = agrees(i, back) ? 1 - i % 2 : i % 2
                frames.append(capture: time - 0.03, delivery: time, side: side, reviewing: true)
            }
        }
        return frames
    }

    private func offer(_ notes: [Hit], frames: PairMotionHistory? = nil, end: Double? = nil) -> PairTimingTrial? {
        PairTimingTrial(setup: setup, pattern: pair, responses: notes, elapsed: end ?? pair.duration,
                        start: start, history: frames ?? history())
    }

    func testMotionUsesSetupIndicesBeforeSpatialSort() {
        let tracker = MotionTracker(setup)
        tracker.model = .automatic
        func side(_ t: Double, left: UInt8, right: UInt8) -> Int? {
            var pixels = [UInt8](repeating: 0, count: 10000)
            for y in 18..<50 {
                for x in 0..<30 {
                    pixels[100 * y + x] = left
                    pixels[100 * y + x + 70] = right
                }
            }
            return tracker.process(GrayFrame(width: 100, height: 100, pixels: pixels, time: t)).pairSide
        }
        XCTAssertNil(side(0, left: 0, right: 0))
        XCTAssertEqual(side(0.02, left: 80, right: 0), 1)
        XCTAssertEqual(side(0.04, left: 80, right: 80), 0)
        XCTAssertNil(side(0.06, left: 0, right: 0))
        XCTAssertNil(side(0.30, left: 0, right: 80))
    }

    func testDeliveryDeadlineAndTiedFramesPreserveTheOffset() {
        var frames = PairMotionHistory()
        for (i, side) in [0, 1, nil, 0, 1].enumerated() {
            let time = 5 + Double(i) * 0.02
            frames.append(capture: time - 0.03, delivery: time, side: side, reviewing: false)
        }
        XCTAssertEqual(frames.side(at: 5.079, framesBack: 0), 0)
        XCTAssertEqual(frames.side(at: 5.08, framesBack: 0), 1)
        XCTAssertNil(frames.side(at: 5.08, framesBack: 2))
        XCTAssertEqual(frames.side(at: 5.08, framesBack: 3), 1)
        XCTAssertEqual(frames.route(Focus([1]), at: 5.08, framesBack: 1).zones, [0])
        for raw in [Focus([]), Focus([1, 0])] {
            XCTAssertEqual(frames.route(raw, at: 5.08, framesBack: 1), raw)
        }
        let raw = Focus([1], directContact: true)
        for back in [-1, 0, 2, 4] {
            XCTAssertEqual(frames.route(raw, at: 5.08, framesBack: back), raw)
        }
        XCTAssertEqual(frames.route(raw, at: 5.24, framesBack: 1), raw)
    }

    func testGapsAndBadTimestampsCannotReuseOldMotion() {
        var frames = PairMotionHistory()
        for t in [1.0, 1.02, 1.24, 1.26] {
            frames.append(capture: t - 0.01, delivery: t, side: 0, reviewing: false)
        }
        XCTAssertNil(frames.side(at: 1.24, framesBack: 0))
        XCTAssertNil(frames.side(at: 1.26, framesBack: 1))
        XCTAssertEqual(frames.side(at: 1.26, framesBack: 0), 0)
        for (capture, delivery) in [(1.25, 1.27), (1.26, 1.26), (1.28, 1.27), (1.27, 1.50), (.nan, 1.28)] {
            var broken = frames
            broken.append(capture: capture, delivery: delivery, side: 1, reviewing: false)
            XCTAssertNil(broken.side(at: 1.28, framesBack: 0))
        }
    }

    func testChoosesBestSharedOffsetAndPrefersShorterTies() throws {
        var notes = reversed
        for i in [0, 1] { notes[i].zone = pair.prompts[i].zone }
        let frames = history { i, back in back == 2 || back == 3 || (back == 1 && i > 0) }
        let trial = try XCTUnwrap(offer(notes, frames: frames))
        XCTAssertEqual(trial.baseline.score.correct, 2)
        XCTAssertEqual(trial.framesBack, 2)
        XCTAssertEqual(trial.earlierCorrect, 8)
        let edge = history { i, back in back == 3 && i >= 2 }
        XCTAssertEqual(offer(notes, frames: edge)?.earlierCorrect, 6)
    }

    func testRejectsOneSidedErrorsOrVotesAndIncompleteChecks() {
        var oneSided = reversed
        for i in [0, 2] { oneSided[i].zone = pair.prompts[i].zone }
        XCTAssertNil(offer(oneSided))
        XCTAssertNil(offer(reversed, frames: history { i, back in back == 1 + i % 2 }))
        XCTAssertNil(offer(reversed, frames: history { i, back in back == 2 || (back == 0 && i % 2 == 0) }))
        XCTAssertNil(offer(reversed, frames: PairMotionHistory()))
        XCTAssertNil(offer(reversed, end: pair.duration - 0.01))
        XCTAssertNil(offer(Array(reversed.dropFirst())))
        XCTAssertNil(offer(reversed + [Hit(reversed[0].time, pair.prompts[0].zone, 80)]))
        var foreign = reversed
        foreign[0].zone = "unknown"
        XCTAssertNil(offer(foreign))
    }

    func testRequiresExactlyTwoUnassistedMicPads() {
        XCTAssertTrue(PairTimingTrial.supports(setup))
        let changes: [(inout Setup) -> Void] = [
            { $0.zones.removeLast() }, { $0.zones.append(Setup.desk.zones[1]) },
            { $0.trigger = .camera }, { $0.zones[1].cameraOnly = true },
            { $0.ensemble = true }, { $0.useSurfaceAudio = true }, { $0.lookAhead = 0.01 },
        ]
        for change in changes {
            var other = setup
            change(&other)
            XCTAssertFalse(PairTimingTrial.supports(other))
        }
    }

    func testRepeatMustImproveBothPadsWithoutMissesChordsOrExtras() throws {
        let trial = try XCTUnwrap(offer(reversed))
        func improved(_ notes: [Hit], end: Double? = nil) -> Bool {
            trial.improved(CheckReview(pattern: pair, responses: notes, elapsed: end ?? pair.duration))
        }
        var balanced = pair.prompts
        for i in [0, 1] { balanced[i].zone = reversed[i].zone }
        XCTAssertTrue(improved(balanced))
        var lopsided = pair.prompts
        for i in [0, 2] { lopsided[i].zone = reversed[i].zone }
        XCTAssertFalse(improved(lopsided))
        XCTAssertFalse(improved(pair.prompts, end: pair.duration - 0.01))
        XCTAssertFalse(improved(Array(pair.prompts.dropLast())))
        XCTAssertFalse(improved(pair.prompts + [Hit(pair.prompts[0].time, reversed[0].zone, 70)]))
        XCTAssertFalse(improved(pair.prompts + [Hit(pair.duration - 1, reversed[0].zone, 70)]))
        let other = try XCTUnwrap(GuidedPattern(alternating: setup.zones[0], and: setup.zones[1]))
        XCTAssertFalse(trial.improved(CheckReview(pattern: other, responses: other.prompts, elapsed: other.duration)))
    }
}
