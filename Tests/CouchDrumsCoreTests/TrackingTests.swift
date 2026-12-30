import XCTest

@testable import CouchDrumsCore

final class TrackingTests: XCTestCase {
    func testReleaseGatesCountUnmatchedAndDeadPads() {
        let kicks = (0..<100).map { Hit(Double($0), "leftKick", 88) }
        let snare = Hit(1, "snare", 76)
        let dead = Score(reference: kicks + [snare], predicted: kicks)
        XCTAssertEqual(dead.accuracy, 1)
        XCTAssertEqual(dead.macro, 0.5)
        XCTAssertEqual(dead.minimum, 0)
        XCTAssertEqual(dead.completion, 0)
        XCTAssertEqual(dead.detail("snare"), "0/1")
        XCTAssertEqual(dead.detail("crash1"), "0/0")
        XCTAssertTrue(Set(["macro", "minimum", "chords"]).isSubset(of: Set(dead.gateFailures)))
        let complete = Score(reference: kicks + [snare], predicted: kicks + [snare])
        XCTAssertTrue(complete.gateFailures.isEmpty)
        XCTAssertEqual(complete.completion, 1)
        XCTAssertNil(Score(reference: kicks, predicted: kicks).completion)
    }
    func testWrongExtraCannotStealCorrectVoiceOfChord() {
        let expected = [Hit(0, "hiHat", 60), Hit(0, "snare", 80)]
        let pair = [Hit(0, "crash1", 60), Hit(0, "hiHat", 60)]
        for group in [pair, Array(pair.reversed())] {
            let s = Score(reference: expected, predicted: group)
            XCTAssertEqual(s.correctZone, 1)
            XCTAssertEqual(s.detail("hiHat"), "1/1")
            XCTAssertEqual(s.completion, 0)
        }
    }
    func testTwoFeetAndTwoHandsCompeteIndependently() {
        var zones = Setup.couch.zones
        var scores = [Float](repeating: 0, count: zones.count)
        scores[0] = 0.8
        scores[1] = 0.9
        scores[2] = 0.75
        XCTAssertEqual(LimbTracker.rank(scores, zones: zones), [1, 0, 2])
        scores[5] = 0.95
        scores[0] = 0.1
        XCTAssertEqual(LimbTracker.rank(scores, zones: zones), [5, 1, 2])
        scores[3] = 1
        scores[1] = 0.1
        XCTAssertEqual(LimbTracker.rank(scores, zones: zones), [3, 5])
        zones[5].cameraOnly = true
        XCTAssertEqual(LimbTracker.rank(scores, zones: zones), [3, 2])
    }
    func testIndependentDescendingTipsProjectIntoPadsBeforeContact() {
        var path = SparseApproach()
        let blank = [UInt8](repeating: 12, count: 200 * 100)
        var pixels = blank
        for x in [62, 140] { for y in 48...59 { for i in x - 3...x + 3 { pixels[y * 200 + i] = 220 } } }
        let frame = GrayFrame(width: 200, height: 100, pixels: pixels, time: 1)
        XCTAssertEqual(
            path.project(frame, resting: blank, dt: 1.0 / 60, lag: 0.05, zones: Setup.desk.zones), [3, 4])
    }
    func testSixVisualStrokesAreScaleInvariantAndSetupLocal() throws {
        var v = [Float](repeating: 0, count: VisualProfile.width)
        v[8] = 1
        var w = v
        w[8] = 0
        w[12] = 2
        let samples = (1...6).map { scale in v.map { $0 * Float(scale) } }
        let profile = try XCTUnwrap(VisualProfile(examples: samples))
        XCTAssertEqual(profile.similarity(v), 1, accuracy: 0.001)
        XCTAssertEqual(profile.similarity(w), 0)
        XCTAssertNil(VisualProfile(examples: [[1]]))
        XCTAssertNil(VisualProfile(examples: samples + [w]))
        var setup = Setup.desk
        setup.zones[0].visual = profile
        XCTAssertEqual(try Setup.read(setup.json()), setup)
        setup.resetControls()
        XCTAssertNil(setup.zones[0].visual)
    }
    func testLagCannotChangeDetectorOrEnableAudioFeatures() throws {
        let replay = try Synthetic.scene(1, challenge: true)
        let reference = try Evaluation().run(replay)
        for ms in [30, 50, 80] {
            let other = try Evaluation(delay: Double(ms) / 1000).run(replay)
            XCTAssertEqual(other.onsets, reference.onsets)
        }
        let track = MotionTracker(replay.session.setup)
        track.model = .limbs
        _ = track.process(replay.frame(0))
        _ = track.process(replay.frame(1))
        XCTAssertEqual(track.visualExample(zone: 0)?.count, 1600)
        XCTAssertNil(track.visualExample(zone: 99))
    }
    func testLeadMetricsCountAllEmissionsAndReferences() {
        let refs = (0..<100).map { Hit(Double($0), "snare", 80) }
        let extras = (100..<112).map { Hit(Double($0), "snare", 80) }
        let over = Score(reference: refs, predicted: refs + extras)
        XCTAssertEqual(over.zonedPrecision, 100.0 / 112)
        XCTAssertEqual(over.zonedRecall, 1)
        XCTAssertEqual(over.gateFailures, ["zoned-precision"])
        let under = Score(reference: refs, predicted: Array(refs.prefix(89)))
        XCTAssertEqual(under.zonedPrecision, 1)
        XCTAssertEqual(under.zonedRecall, 0.89)
        XCTAssertEqual(under.gateFailures, ["zoned-recall"])
        XCTAssertTrue(Score(reference: refs, predicted: Array(refs.prefix(90))).gateFailures.isEmpty)
    }
    func testSecondaryVoicesNeedTheirOwnEvidence() {
        var zones = Setup.couch.zones
        var scores: [Float] = [0.54, 0.1, 0.48, 0.37, 0.4, 0.39, 0.34, 0.12, 0.1]
        XCTAssertEqual(LimbTracker.prune(scores, zones: zones), [0])
        scores[2] = 0.75
        scores[5] = 0.40
        XCTAssertEqual(LimbTracker.prune(scores, zones: zones), [2, 5])
        scores[1] = 0.55
        XCTAssertEqual(LimbTracker.prune(scores, zones: zones), [2, 1, 5])
        scores[3] = 0.67
        XCTAssertEqual(LimbTracker.prune(scores, zones: zones), [2, 3, 1])
        zones[2].cameraOnly = true
        XCTAssertEqual(LimbTracker.prune(scores, zones: zones), [3, 1, 5])
        for i in zones.indices { zones[i].cameraOnly = true }
        XCTAssertTrue(LimbTracker.prune(scores, zones: zones).isEmpty)
    }
    func testVisualRecurrenceRequiresHistoryAndResetsOnDiscontinuity() {
        var history = MotionRecurrence()
        let fields = [[Float](repeating: 1, count: LimbFields.width)]
        func feed(_ time: Double, _ s: Float = 0.75) -> Float? {
            history.project(time: time, fields: fields, measured: [s], lead: 0.08)?.scores.first
        }
        XCTAssertNil(feed(0))
        for i in 1...250 { _ = feed(Double(i) / 60) }
        // A new measurement cannot be its own past neighbor.
        XCTAssertEqual(feed(251.0 / 60, 0), 0.75)
        XCTAssertNil(feed(5))
        XCTAssertNil(feed(4))
    }
    func testBothAppsUseTheSweepWinnerOnStartAndSetupChange() throws {
        let pipeline = Evaluation()
        XCTAssertEqual(VisionModel.selected, .automatic)
        XCTAssertEqual(pipeline.model, VisionModel.selected)
        XCTAssertTrue(pipeline.predict)
        let live = LiveAnalyzer(.desk)
        XCTAssertEqual(live.model, pipeline.model)
        let setup = Setup.couch
        XCTAssertEqual(setup.lookAhead, 0)
        XCTAssertFalse(setup.useSurfaceAudio == true)
        XCTAssertEqual(setup.guardSeconds, 0.016)
        let generation = live.reset(setup)
        XCTAssertEqual(live.model, pipeline.model)
        let sweep = MotionTracker(setup)
        XCTAssertEqual(sweep.model, pipeline.model)
        XCTAssertEqual(sweep.predict, pipeline.predict)
        // Dense, changing frames drive the learned path in both targets.
        for i in 0..<54 {
            let time = Double(i) / 60
            let pixels = (0..<(96 * 54)).map { UInt8(truncatingIfNeeded: $0 * 23 + i * 29) }
            let frame = GrayFrame(width: 96, height: 54, pixels: pixels, time: time)
            let (current, result, _) = live.analyze(frame, arrival: time + 0.05)
            XCTAssertEqual(current, generation)
            XCTAssertEqual(result.scene, sweep.process(frame, lag: (time + 0.05) - time).scene)
        }
    }
}
