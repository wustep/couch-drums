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
        XCTAssertEqual(trial.baseline?.score.correct, 2)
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

    func testSameAttacksCanDisproveAnApparentlyBetterRepeat() throws {
        let trial = try XCTUnwrap(offer(reversed))
        func compare(_ played: [Hit], _ ordinary: [Hit]) throws -> PairTimingComparison {
            try XCTUnwrap(PairTimingComparison(
                pattern: pair, played: played, uncorrected: ordinary, elapsed: pair.duration))
        }
        let unchanged = try compare(pair.prompts, pair.prompts)
        XCTAssertTrue(trial.improved(unchanged.earlier))
        XCTAssertFalse(unchanged.helpedBoth)
        XCTAssertEqual(unchanged.fixed, 0)
        var ordinary = pair.prompts
        for i in [0, 2, 4, 6] { ordinary[i].zone = reversed[i].zone }
        XCTAssertFalse(try compare(pair.prompts, ordinary).helpedBoth)

        var played = pair.prompts
        played[1].zone = reversed[1].zone
        ordinary[3].zone = reversed[3].zone
        let tied = try compare(played, ordinary)
        XCTAssertEqual(tied.fixed, 5)
        XCTAssertEqual(tied.spoiled, 1)
        XCTAssertFalse(tied.helpedBoth)
        ordinary[5].zone = reversed[5].zone
        let better = try compare(played, ordinary)
        XCTAssertTrue(better.helpedBoth)
        XCTAssertEqual(better.fixed, 6)
        XCTAssertEqual(better.spoiled, 1)
        XCTAssertEqual(better.earlier.score.correct, 7)
        XCTAssertEqual(better.ordinary.score.correct, 2)
    }

    func testComparisonRejectsMissingExtraStaleOrUnpairedResponses() {
        func rejects(_ played: [Hit], _ raw: [Hit], elapsed: Double? = nil) {
            XCTAssertNil(PairTimingComparison(
                pattern: pair, played: played, uncorrected: raw, elapsed: elapsed ?? pair.duration))
        }
        rejects(pair.prompts, reversed)
        rejects(pair.prompts, pair.prompts, elapsed: pair.duration - 0.01)
        rejects(pair.prompts, Array(pair.prompts.dropLast()))
        let extra = pair.prompts + [Hit(pair.duration - 1, pair.prompts[0].zone, 75)]
        rejects(extra, extra)
        var notes = pair.prompts
        notes[1].time = notes[0].time
        rejects(notes, notes)
        notes = pair.prompts
        notes[0].zone = "stranger"
        rejects(pair.prompts, notes)
        rejects(notes, pair.prompts)
    }

    func testEarlierFrameComparesAgainstTheChoiceForThisCrossing() throws {
        for returning in [false, true] {
            try compareEarlierFrame(returning: returning)
        }
    }

    private func compareEarlierFrame(returning: Bool) throws {
        let scene = Focus([1], rebound: .init(start: 1, fallback: 0, evidence: [:], returning: returning))
        for side in [0, 1] {
            var frames = PairMotionHistory()
            for t in [1.01, 1.05, 1.09] {
                frames.append(capture: t - 0.01, delivery: t, side: side, reviewing: false)
            }
            let trial = frames.route(scene, at: 1.09, framesBack: 1)
            for q in [32, 64] {
                for previous in [0.85, 0.999, 1] {
                    let engine = DrumAudio()
                    XCTAssertTrue(engine.configure(setup))
                    var pcm = [Float](repeating: 0, count: q)
                    var left = pcm, right = pcm
                    pcm[0] = 0.6
                    pcm.withUnsafeBufferPointer {
                        engine.simulate($0, at: previous, scene: Focus([]), left: &left, right: &right)
                        engine.simulate($0, at: 1.1, scene: trial, left: &left, right: &right)
                    }
                    let event = try XCTUnwrap(engine.poll())
                    let regular = previous < (returning ? 0.9 : 1) ? 1 : 0
                    XCTAssertEqual(event.zone, side)
                    XCTAssertEqual(event.originalPairZone, side == regular ? nil : regular)
                    XCTAssertEqual(event.originalPairZone, trial.atOnset(previous: previous, current: 1.1).originalPairZone)
                    XCTAssertNil(engine.poll())
                }
            }
        }
    }

    func testRenderedHitCarriesOnlyTheChoiceItReplaced() throws {
        var history = PairMotionHistory()
        for i in 0...2 {
            let time = 0.9 + Double(i) * 0.04
            history.append(capture: time - 0.01, delivery: time, side: 1, reviewing: false)
        }
        let changed = history.route(Focus([0]), at: 1, framesBack: 1)
        let ordinary = Focus([1])
        XCTAssertEqual(changed.zones, ordinary.zones)
        XCTAssertNotEqual(changed, ordinary)
        XCTAssertEqual(changed.filter { _ in true }, changed)
        XCTAssertNil(changed.filter { _ in false }.originalPairZone)
        for q in [32, 64] {
            let engine = DrumAudio()
            XCTAssertTrue(engine.configure(setup))
            func events(_ scene: Focus, _ t: Double) -> [Played] {
                var pcm = [Float](repeating: 0, count: q)
                var left = pcm, right = pcm
                pcm[4] = 0.6
                pcm.withUnsafeBufferPointer {
                    engine.simulate($0, at: t, scene: scene, left: &left, right: &right)
                }
                var result = [Played]()
                while let event = engine.poll() { result.append(event) }
                return result
            }
            let first = events(changed, 1)
            XCTAssertEqual(first.map(\.zone), [1])
            XCTAssertEqual(first.first?.originalPairZone, 0)
            XCTAssertEqual(try XCTUnwrap(first.first).input, 1 + 4.0 / 48_000, accuracy: 1e-9)
            let next = events(ordinary, 2)
            XCTAssertEqual(next.map(\.zone), [1])
            XCTAssertNil(next.first?.originalPairZone)
            XCTAssertEqual(next.first?.velocity, first.first?.velocity)
            let chord = events(Focus([1, 0]), 3)
            XCTAssertEqual(chord.map(\.zone), [1, 0])
            XCTAssertTrue(chord.allSatisfy { $0.originalPairZone == nil })
            XCTAssertTrue(events(Focus([]), 4).isEmpty)
            XCTAssertEqual(engine.dropped, 0)
        }
    }
}
