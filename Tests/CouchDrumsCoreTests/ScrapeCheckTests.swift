import XCTest
@testable import CouchDrumsCore

final class ScrapeCheckTests: XCTestCase {
    private let setup = Setup.tablePair
    private var pattern: GuidedPattern {
        GuidedPattern(scrapeCheck: setup.zones[0], and: setup.zones[1])!
    }

    private func review(skipping: Set<Int> = [], extra: [Double] = [], end: Double? = nil) -> CheckReview {
        let p = pattern
        let notes = p.prompts.enumerated().compactMap { skipping.contains($0.offset) ? nil : $0.element }
        return CheckReview(pattern: p, responses: notes + extra.map { Hit($0, setup.zones[0].id, 40) },
                           elapsed: end ?? p.duration)
    }

    func testSlideExtendsTheOriginalCheckAndOwnsItsStartBoundary() throws {
        let pair = try XCTUnwrap(GuidedPattern(pair: setup.zones[0], and: setup.zones[1]))
        let p = pattern
        XCTAssertEqual(p.prompts, pair.prompts)
        XCTAssertNil(pair.slideStart)
        XCTAssertEqual(p.slideStart, pair.duration)
        XCTAssertEqual(p.duration, 12.9, accuracy: 1e-8)
        let slide = try XCTUnwrap(p.slideStart)
        let extra = [0.4, p.restStart!, slide.nextDown, slide, slide + 0.15, p.duration.nextDown]
        let full = review(extra: extra)
        XCTAssertTrue(full.isScrapeCheck && full.finished)
        XCTAssertEqual(full.score.correct, 8)
        XCTAssertEqual(full.score.extras, 6)
        XCTAssertEqual(full.restHits, 2)
        XCTAssertEqual(full.restDuration, 2)
        XCTAssertEqual(full.slideHits, 3)
        XCTAssertEqual(full.slideDuration, 3)
        let partial = review(extra: extra, end: slide + 0.1)
        XCTAssertEqual(partial.restHits, 2)
        XCTAssertEqual(partial.slideHits, 1)
        XCTAssertEqual(partial.slideDuration, 0.1, accuracy: 1e-8)
        XCTAssertNil(SensitivityTrial(report: partial, setup: setup))
        let mic = try XCTUnwrap(MicComparison(pattern: p, usual: extra, trial: []))
        XCTAssertEqual(mic.usual.restHits, 2)
        XCTAssertEqual(mic.usual.slideHits, 3)
        XCTAssertEqual(mic.usual.extras, 6)
    }

    func testLowerNeedsEveryPromptAndFewerSlideNotesAndCrossings() throws {
        let p = pattern, taps = p.prompts.map(\.time)
        let noises = [10.2, 10.6]
        let baseline = review(extra: noises)
        let trial = try XCTUnwrap(SensitivityTrial(report: baseline, setup: setup))
        XCTAssertEqual(trial.direction, .less)
        XCTAssertNil(SensitivityTrial(report: review(extra: [8.8]), setup: setup))
        XCTAssertNil(SensitivityTrial(report: review(skipping: [0], extra: noises), setup: setup))
        XCTAssertNil(SensitivityTrial(report: review(skipping: [0, 1], extra: noises), setup: setup))
        let fewer = MicComparison(pattern: p, usual: taps + noises, trial: taps + [10.2])
        XCTAssertNil(trial.issue(review(extra: [10.4]), comparison: fewer))
        XCTAssertEqual(trial.issue(review(extra: noises), comparison: fewer), .noSlideReduction)
        XCTAssertEqual(trial.issue(review(extra: [0.4]), comparison: fewer), .extraWhileTapping)
        XCTAssertEqual(trial.issue(review(extra: [8.2]), comparison: fewer), .moreDuringRest)
        XCTAssertEqual(trial.issue(review(skipping: [2]), comparison: fewer), .missedPad)
        let tie = MicComparison(pattern: p, usual: taps + [8.1] + noises, trial: taps + noises)
        XCTAssertEqual(trial.issue(review(), comparison: tie), .microphone(.noSlideReduction))
        let move = MicComparison(pattern: p, usual: taps + noises, trial: [0.5] + taps)
        XCTAssertEqual(trial.issue(review(), comparison: move), .microphone(.extraWhileTapping))
        let ordinary = GuidedPattern(pair: setup.zones[0], and: setup.zones[1])!
        let wrongPattern = MicComparison(pattern: ordinary, usual: taps + [8.1], trial: taps)
        XCTAssertEqual(trial.issue(review(), comparison: wrongPattern), .incomplete)
    }

    func testTapTimingCannotBeReplacedByALaterRebound() throws {
        let p = pattern, taps = p.prompts.map(\.time)
        let trial = try XCTUnwrap(SensitivityTrial(report: review(extra: [10.6]), setup: setup))
        for shift in [0.001, 0.005, 0.006, 0.1] {
            var heard = taps
            heard[3] += shift
            let mic = MicComparison(pattern: p, usual: taps + [10.6], trial: heard)
            XCTAssertEqual(trial.issue(review(), comparison: mic),
                           shift <= 0.005 ? nil : .microphone(.differentAttack))
        }
    }

    func testRecoveringASoftTapCannotPayForNewSlideTriggers() throws {
        let p = pattern, taps = p.prompts.map(\.time)
        let trial = try XCTUnwrap(SensitivityTrial(report: review(skipping: [0, 1]), setup: setup))
        XCTAssertEqual(trial.direction, .more)
        let quiet = MicComparison(pattern: p, usual: Array(taps.dropFirst(2)), trial: taps)
        XCTAssertNil(trial.issue(review(), comparison: quiet))
        let noisier = MicComparison(pattern: p, usual: Array(taps.dropFirst(2)) + [8.5], trial: taps + [11])
        XCTAssertEqual(trial.issue(review(), comparison: noisier), .microphone(.moreDuringSlide))
        XCTAssertEqual(trial.issue(review(extra: [11]), comparison: quiet), .moreExtras)
    }

    func testTwoWarmDetectorsAgreeOnBaselineAndCatchLostSoftTaps() throws {
        let p = pattern
        var kit = setup
        kit.bleedRejection = false
        let lower = try XCTUnwrap(SensitivityTrial(report: review(extra: [10.25, 12.25]), setup: kit))
        for q in [64, 32] {
            for pass in 0...2 {
                let engine = DrumAudio()
                XCTAssertTrue(engine.configure(kit))
                let start = 100.0
                let started = pass == 0
                    ? engine.beginScrapeCheck(setup: kit, pattern: p, start: start)
                    : engine.beginMicComparison(lower, setup: kit, pattern: p, start: start)
                XCTAssertTrue(started)
                var mic = [Float](repeating: 0, count: 620800)
                for (i, cue) in p.prompts.enumerated() {
                    mic[Int((cue.time * 48000).rounded())] = pass == 2 && i == 0 ? 0.025 : 0.18
                }
                for time in [10.25, 12.25] { mic[Int(time * 48000)] = 0.025 }
                var left = [Float](repeating: 0, count: q), right = left
                var status = MicComparison.Progress.collecting
                var notes = [Hit]()
                mic.withUnsafeBufferPointer { samples in
                    for i in stride(from: 0, to: 620800, by: q) {
                        let time = Double(i) / 48000
                        engine.simulate(UnsafeBufferPointer(rebasing: samples[i..<(i + q)]),
                                        at: start + time, scene: Focus([0]), left: &left, right: &right)
                        if case .collecting = status { status = engine.pollMicComparison() }
                        while let event = engine.poll() {
                            notes.append(Hit(event.input - start, kit.zones[0].id, event.velocity))
                        }
                    }
                }
                guard case .complete(let value) = status else { return XCTFail("Incomplete callback interval") }
                XCTAssertEqual(engine.dropped, 0)
                XCTAssertEqual(value.usual.hits, 8)
                XCTAssertEqual(value.usual.slideHits, 2)
                XCTAssertEqual(value.trial.restHits, 0)
                XCTAssertEqual(value.trial.slideHits, pass == 0 ? 2 : 0)
                XCTAssertEqual(value.trial.hits, pass == 2 ? 7 : 8)
                let actual = CheckReview(pattern: p, responses: notes, elapsed: p.duration)
                XCTAssertEqual(actual.slideHits, value.trial.slideHits)
                XCTAssertEqual(actual.score.hits, value.trial.hits)
                if pass == 0 { XCTAssertEqual(value.usual, value.trial) }
                else { XCTAssertEqual(value.issue(for: .less), pass == 2 ? .lostResponse : nil) }
            }
        }
    }
}
