import XCTest
@testable import CouchDrumsCore

final class MicComparisonTests: XCTestCase {
    private let setup = Setup.starter
    private var pattern: GuidedPattern {
        GuidedPattern(alternating: setup.zones[0], and: setup.zones[1])!
    }

    func testSameRepeatCanDisqualifyAnImprovedPerformance() throws {
        let p = pattern
        let repeatReview = CheckReview(pattern: p, responses: p.prompts, elapsed: p.duration)
        let all = p.prompts.map(\.time)
        for lower in [false, true] {
            var first = Array(p.prompts.dropLast(lower ? 0 : 2))
            if lower { first.append(Hit(p.duration - 0.1, p.prompts[0].zone, 60)) }
            let report = CheckReview(pattern: p, responses: first, elapsed: p.duration)
            let trial = try XCTUnwrap(SensitivityTrial(report: report, setup: setup))
            XCTAssertTrue(trial.improved(repeatReview))
            XCTAssertEqual(trial.issue(repeatReview, comparison: nil), .incomplete)
            let tie = MicComparison(pattern: p, usual: all, trial: all)
            XCTAssertEqual(trial.issue(repeatReview, comparison: tie), .microphone(lower ? .sameExtras : .sameCoverage))
            let improvement = MicComparison(pattern: p, usual: first.map(\.time), trial: all)
            XCTAssertNil(trial.issue(repeatReview, comparison: improvement))
            // A better mic count cannot outweigh a wrong pad.
            var notes = p.prompts
            notes[0] = Hit(notes[0].time, setup.zones[2].id, 75)
            let wrong = CheckReview(pattern: p, responses: notes, elapsed: p.duration)
            XCTAssertEqual(trial.issue(wrong, comparison: improvement), .wrongPad)
        }
    }

    func testCoverageTracksEachPromptIncludingRepeatsAndTheRest() throws {
        let p = pattern, t = p.prompts.map(\.time)
        func compare(_ a: [Double], _ b: [Double]) throws -> MicComparison {
            try XCTUnwrap(MicComparison(pattern: p, usual: a, trial: b))
        }
        let lost = try compare([t[0], t[1]], [t[1], t[2], t[3]])
        XCTAssertEqual(lost.issue(for: .more), .lostResponse)
        let edges = try compare([t[0]], [t[0] - p.radius, t[0] + p.radius, t[1] + p.radius])
        XCTAssertEqual(edges.trial.hits, 2)
        XCTAssertEqual(edges.trial.extras, 1)
        XCTAssertEqual(edges.issue(for: .more), .extraResponses)
        let rest = try compare([0.1, 0.5] + t, t + [p.restStart!])
        XCTAssertEqual(rest.issue(for: .less), .moreDuringRest)
        XCTAssertEqual(rest.trial.restHits, 1)
        XCTAssertEqual(rest.trial.extras, 1)
        for bad in [[-0.1], [p.duration], [.nan], [.infinity], [1, 1], [2, 1]] {
            XCTAssertNil(MicComparison(pattern: p, usual: bad, trial: t))
            XCTAssertNil(MicComparison(pattern: p, usual: t, trial: bad))
        }
        let quick = GuidedPattern(playtest: setup, quick: true)
        let hit = quick.prompts.map(\.time)
        let check = try XCTUnwrap(MicComparison(pattern: quick, usual: [0.1] + hit, trial: hit))
        XCTAssertNil(check.issue(for: .less))
        XCTAssertEqual(check.trial.restHits, 0)
        XCTAssertNil(MicComparison(pattern: GuidedPattern(playtest: setup, quick: false), usual: [], trial: []))
    }

    func testSameInputWithLearnedFloorSilenceChordsAndSurfaceRouting() throws {
        for q in [32, 64] {
            for surface in [true, false] {
                try simulateTrial(q: q, surface: surface)
            }
        }
    }

    private func simulateTrial(q: Int, surface: Bool) throws {
        let p = pattern, rate = 48000.0, start = 10.0
        let first = CheckReview(pattern: p, responses: Array(p.prompts.dropLast(2)), elapsed: p.duration)
        var kit = setup
        for i in kit.zones.indices { kit.zones[i].guideRMS = 0.12 }
        kit.bleedRejection = false
        kit.useSurfaceAudio = surface
        kit.lookAhead = 0.025
        let trial = try XCTUnwrap(SensitivityTrial(report: first, setup: kit))
        let engine = DrumAudio()
        XCTAssertTrue(engine.configure(kit))
        if surface { engine.captureSurfaces(true) }
        XCTAssertTrue(engine.beginMicComparison(trial, setup: kit, pattern: p, start: start))
        let samples = Int((p.duration * rate).rounded())
        var pcm = [Float](repeating: 0, count: samples + 2048)
        // Below both floors, trial only, then both. The first trial-only
        // crossing has no focus. The next plays a two-note chord.
        pcm[Int(p.prompts[0].time * rate)] = 0.03
        pcm[Int(p.prompts[1].time * rate)] = 0.06
        pcm[Int(p.prompts[2].time * rate)] = 0.06
        pcm[Int(p.prompts[3].time * rate)] = 0.2
        pcm[samples - 1] = 0.06
        var left = [Float](repeating: 0, count: q), right = left
        var progress = MicComparison.Progress.collecting
        var played = [Int]()
        try pcm.withUnsafeBufferPointer { buffer in
            for i in stride(from: 0, to: samples + 1900, by: q) {
                let time = Double(i) / rate
                let focus = Focus(time < 2.7 ? [] : time < 3.5 ? [0, 1] : [0])
                if surface { engine.focus(focus, at: start + time) }
                engine.simulate(UnsafeBufferPointer(rebasing: buffer[i..<(i+q)]), at: start + time,
                                scene: surface ? nil : focus, left: &left, right: &right)
                if surface {
                    engine.processSurfaces(kit, now: start + time, learning: false) { _, _ in XCTFail() }
                }
                while let note = engine.poll() { played.append(note.zone) }
                if case .collecting = progress {
                    progress = engine.pollMicComparison()
                    if case .complete = progress {
                        XCTAssertGreaterThanOrEqual(time + 0.0035, p.duration + kit.lookAhead - 1/rate)
                        XCTAssertEqual(played, [0, 1, 0, 0])
                    }
                    if case .invalid = progress { throw CocoaError(.fileReadCorruptFile) }
                }
            }
        }
        guard case .complete(let result) = progress else { return XCTFail("The final input slice was not reported") }
        XCTAssertEqual(result.usual.hits, 1)
        XCTAssertEqual(result.trial.hits, 3)
        XCTAssertEqual(result.trial.extras, 1)
        XCTAssertEqual(result.trial.restHits, 1)
        XCTAssertEqual(result.issue(for: .more), .moreDuringRest)
        XCTAssertEqual(played, [0, 1, 0, 0])
        XCTAssertEqual(engine.dropped, 0)
    }

    func testAudioInterruptionOrStaleComparisonCannotSupplyResults() throws {
        let p = pattern
        let report = CheckReview(pattern: p, responses: Array(p.prompts.dropLast(2)), elapsed: p.duration)
        let trial = try XCTUnwrap(SensitivityTrial(report: report, setup: setup))
        let audio = DrumAudio()
        XCTAssertTrue(audio.configure(setup))
        var other = setup
        other.threshold *= 2
        XCTAssertFalse(audio.beginMicComparison(trial, setup: other, pattern: p, start: 1))
        var left = [Float](repeating: 0, count: 32), right = left
        func block(_ t: Double) {
            [Float](repeating: 0, count: 32).withUnsafeBufferPointer {
                audio.simulate($0, at: t, scene: nil, left: &left, right: &right)
            }
        }
        for stop in 0...5 {
            XCTAssertTrue(audio.beginMicComparison(trial, setup: setup, pattern: p, start: 1))
            block(stop == 0 ? 1.1 : 1)
            switch stop {
            case 1: block(1.2)
            case 2: audio.cancelMicComparison()
            case 3: audio.stop()
            case 4: XCTAssertTrue(audio.configure(other))
            case 5: block(0.95)
            default: break
            }
            guard case .invalid = audio.pollMicComparison() else { return XCTFail("Stale trial \(stop)") }
            XCTAssertTrue(audio.configure(setup))
        }
    }
}
