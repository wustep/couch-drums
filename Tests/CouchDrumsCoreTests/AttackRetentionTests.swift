import XCTest
@testable import CouchDrumsCore

final class AttackRetentionTests: XCTestCase {
    func testAllChecksAllowFiveMillisecondsButRejectOneMoreSampleEitherWay() throws {
        let setup = Setup.tablePair
        let a = setup.zones[0], b = setup.zones[1]
        for pattern in [GuidedPattern(playtest: setup, quick: true), GuidedPattern(pair: a, and: b)!,
                        GuidedPattern(scrapeCheck: a, and: b)!] {
            let cues = pattern.prompts.map(\.time)
            for direction in [SensitivityTrial.Direction.more, .less] {
                let usual = direction == .more ? Array(cues.dropLast()) : cues + [pattern.duration - 0.1]
                for frames in [-241, -240, -1, 0, 1, 240, 241] {
                    var heard = cues
                    heard[1] += Double(frames) / 48_000
                    let result = try XCTUnwrap(MicComparison(pattern: pattern, usual: usual, trial: heard))
                    if abs(frames) > 240 {
                        XCTAssertEqual(result.issue(for: direction), result.isScrapeCheck ? .differentAttack : nil)
                        let shift = try XCTUnwrap(result.shiftedAttack)
                        XCTAssertEqual(shift.zone, pattern.prompts[1].zone)
                        XCTAssertEqual(shift.repetition, pattern.repetition(at: 1))
                        XCTAssertEqual(shift.offset, Double(frames) / 48_000, accuracy: 1e-9)
                    } else {
                        XCTAssertNil(result.issue(for: direction))
                        XCTAssertNil(result.shiftedAttack)
                    }
                }
            }
        }
    }

    func testOnlyFirstResponsesCountAndNewlyCoveredWindowsMayHaveNoReference() throws {
        let pads = Setup.tablePair.zones
        let pattern = try XCTUnwrap(GuidedPattern(pair: pads[0], and: pads[1]))
        let cues = pattern.prompts.map(\.time)
        let usual = Array(cues.prefix(6)) + [cues[5] + 0.08]
        var played = cues
        played[5] += 0.08
        let changed = try XCTUnwrap(MicComparison(pattern: pattern, usual: usual, trial: played))
        XCTAssertEqual(changed.usual.hits, 6)
        XCTAssertEqual(changed.trial.hits, 8)
        XCTAssertNil(changed.issue(for: .more))
        XCTAssertEqual(changed.shiftedAttack?.repetition, 4)
        XCTAssertEqual(changed.shiftedCount, 1)
        var moved = played
        moved[0] += 0.02
        XCTAssertEqual(MicComparison(pattern: pattern, usual: usual, trial: moved)?.shiftedCount, 2)
        played[5] = cues[5]
        played[6] += 0.15
        let recovered = try XCTUnwrap(MicComparison(pattern: pattern, usual: usual, trial: played))
        XCTAssertNil(recovered.issue(for: .more))
        XCTAssertNil(recovered.shiftedAttack)
    }

    func testAnOrdinaryShiftCannotOverrideAWrongPadOrAnUnchangedScore() throws {
        let setup = Setup.tablePair
        let pattern = GuidedPattern(playtest: setup, quick: true)
        let baseline = Array(pattern.prompts.dropLast(2))
        let before = CheckReview(pattern: pattern, responses: baseline, elapsed: pattern.duration)
        let trial = try XCTUnwrap(SensitivityTrial(report: before, setup: setup))
        var notes = pattern.prompts
        notes[0].time += 0.08
        let heard = notes.map(\.time)
        let mic = try XCTUnwrap(MicComparison(pattern: pattern, usual: baseline.map(\.time), trial: heard))
        XCTAssertNotNil(mic.shiftedAttack)
        let clean = CheckReview(pattern: pattern, responses: notes, elapsed: pattern.duration)
        XCTAssertEqual(trial.issue(clean, comparison: mic), .microphone(.differentAttack))
        notes[0].zone = notes.last!.zone
        let wrong = CheckReview(pattern: pattern, responses: notes, elapsed: pattern.duration)
        XCTAssertEqual(trial.issue(wrong, comparison: mic), .wrongPad)
        let tied = MicComparison(pattern: pattern, usual: pattern.prompts.map(\.time), trial: heard)
        XCTAssertEqual(trial.issue(clean, comparison: tied), .microphone(.sameCoverage))
        XCTAssertEqual(trial.issue(before, comparison: mic), .noRecovery)
    }

    func testProductionMicTrialFlagsAReboundOrAnEarlierNoiseBeforeSaving() throws {
        for q in [64, 32] {
            for pair in [true, false] {
                for lower in [true, false] {
                    for changed in [false, true] {
                        try runTrial(q: q, pair: pair, lower: lower, changed: changed)
                    }
                }
            }
        }
    }

    // At higher sensitivity a quiet edge 12 ms before the intended attack
    // opens the 16 ms guard. At lower sensitivity a louder second sound
    // 80 ms later can replace an intended light tap. Both still score 100%.
    private func runTrial(q: Int, pair: Bool, lower: Bool, changed: Bool) throws {
        var setup = Setup.tablePair
        setup.bleedRejection = false
        let pattern = pair ? GuidedPattern(pair: setup.zones[0], and: setup.zones[1])!
                           : GuidedPattern(playtest: setup, quick: true)
        let start = 50.0, rate = 48_000.0, length = Int((rate * pattern.duration).rounded())
        var pcm = [Float](repeating: 0, count: length + 512)
        var baseline = Array(pattern.prompts.dropLast(lower ? 0 : 2))
        if lower {
            for t in [0.25, 0.75] {
                baseline.append(Hit(t, setup.zones[0].id, 55))
                pcm[Int(t * rate)] = 0.026
            }
        }
        for (i, cue) in pattern.prompts.enumerated() {
            let index = Int((cue.time * rate).rounded())
            pcm[index] = !lower && i >= pattern.prompts.count - 2 ? 0.013 : 0.14
            if changed && i == 0 {
                if lower {
                    pcm[index] = 0.026
                    pcm[index + 3840] = 0.14
                } else {
                    pcm[index - 576] = 0.013
                }
            }
        }
        let first = CheckReview(pattern: pattern, responses: baseline, elapsed: pattern.duration)
        let trial = try XCTUnwrap(SensitivityTrial(report: first, setup: setup))
        let engine = DrumAudio()
        XCTAssertTrue(engine.configure(setup))
        XCTAssertTrue(engine.beginMicComparison(trial, setup: setup, pattern: pattern, start: start))
        var notes = [Hit](), input: MicComparison?
        var left = [Float](repeating: 0, count: q), right = left
        var cue = 0
        pcm.withUnsafeBufferPointer { samples in
            for i in stride(from: 0, to: length + 256, by: q) {
                let time = Double(i) / rate
                if cue + 1 < pattern.prompts.count, time > pattern.prompts[cue].time + 0.4 { cue += 1 }
                let zone = pattern.prompts[cue].zone == setup.zones[0].id ? 0 : 1
                engine.simulate(UnsafeBufferPointer(rebasing: samples[i..<(i + q)]), at: start + time,
                                scene: Focus([zone]), left: &left, right: &right)
                if case .complete(let value) = engine.pollMicComparison() { input = value }
                while let e = engine.poll() {
                    notes.append(Hit(e.input - start, setup.zones[e.zone].id, e.velocity))
                }
                if input != nil { break }
            }
        }
        let comparison = try XCTUnwrap(input)
        let heard = CheckReview(pattern: pattern, responses: notes, elapsed: pattern.duration)
        XCTAssertEqual(heard.score.correct, pattern.prompts.count)
        XCTAssertEqual(heard.score.extras, 0)
        XCTAssertTrue(trial.improved(heard))
        XCTAssertEqual(comparison.trial.hits, pattern.prompts.count)
        XCTAssertEqual(comparison.trial.extras, 0)
        XCTAssertEqual(comparison.usual.hits, lower ? pattern.prompts.count : pattern.prompts.count - 2)
        XCTAssertEqual(comparison.usual.extras, lower ? (changed ? 3 : 2) : 0)
        XCTAssertEqual(trial.issue(heard, comparison: comparison), changed ? .microphone(.differentAttack) : nil)
        if changed {
            let shift = try XCTUnwrap(comparison.shiftedAttack)
            XCTAssertEqual(shift.offset, lower ? 0.08 : -0.012, accuracy: 1e-8)
            XCTAssertEqual(shift.repetition, 1)
        }
        XCTAssertEqual(engine.dropped, 0)
    }
}
