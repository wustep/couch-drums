// Appended to the R41 Cadence.swift probe in an isolated SwiftPM test target.
// Reuse its loader, original guide and device-free eight-prompt playback.
private struct RetakeJob: Decodable {
    let folder: String
    let scene: String
    let first: Int? // R41 cue order, absent for a private performance
}

private struct RetakeLabels: Decodable {
    let labels: [Scene.Tap]
}

private extension Scene {
    // Reuse the accepted sound windows. Only the first two valid camera samples
    // reach each candidate. Apply one candidate at a time to a fresh setup copy.
    func interrupted(_ take: Replay, onsets: [Double]) -> [SurfaceGuide] {
        let kit = take.session.setup
        let camera = LiveAnalyzer(kit)
        var guides = kit.zones.map { _ in SurfaceGuide() }
        var frame = 0, used = Set<Double>()
        XCTAssertEqual(Set(guide.map(\.time)).count, guide.count)
        for t in onsets where t + 0.005 < cut {
            guard let mark = guide.min(by: { (abs($0.time - t), $0.time) < (abs($1.time - t), $1.time) }),
                  abs(mark.time - t) <= 0.035, let i = kit.zones.firstIndex(where: { $0.id == mark.zone }),
                  !guides[i].complete, used.insert(mark.time).inserted else { continue }
            camera.collect(i)
            while frame < take.session.frameTimes.count, take.session.frameTimes[frame] <= t {
                _ = camera.analyze(take.frame(frame), arrival: take.session.frameTimes[frame])
                frame += 1
            }
            let start = Int((t * rate).rounded())
            let end = start + Int((0.005 * rate).rounded())
            let sound = SurfaceSignature(samples: Array(take.mic[start..<end]), rate: rate)
            if guides[i].motionCount < 2 {
                guides[i].observe(time: t, signature: sound, camera: camera, deadline: t)
            } else {
                guides[i].observe(time: t, signature: sound, vector: nil)
            }
        }
        return guides
    }
}

private struct RetakeResult {
    let hits: [Hit]
    let score: Score
    let rest: Int

    init(_ setup: Setup, scene: Scene, input: Replay, pipeline: Evaluation,
         pattern: GuidedPattern?, labels: [Hit]) throws {
        if let pattern {
            let run = Exercise(setup: setup, pattern: pattern, start: scene.cut, lag: 0, quantum: pipeline.quantum)
            let (take, _) = try run.play(input, offer: .none)
            let review = run.review(take)
            hits = take.played
            rest = review.restHits
            // R41 uses disjoint prompt windows and single-note routing. Verify
            // each per-prompt pairing against the actual app's CheckReview.
            score = Score(reference: pattern.prompts, predicted: hits, tolerance: pattern.radius)
            XCTAssertEqual(score.correctZone, review.score.correct)
            XCTAssertEqual(score.matched, review.score.hits)
            XCTAssertEqual(score.extras.count, review.score.extras)
        } else {
            var take = input
            take.session.setup = setup
            let end = Double(input.mic.count) / scene.rate
            hits = try pipeline.run(take).hits.filter { (scene.cut..<end).contains($0.time) }
            rest = 0
            score = Score(reference: labels, predicted: hits)
        }
    }

    var counts: [String: Int] {
        ["expected": score.expected, "emitted": score.detected, "matched": score.matched,
         "correct": score.correctZone, "extras": score.extras.count, "rest": rest]
    }

    // Count a recovered or lost response separately from a different pad
    // assignment. A missed target remains in the denominator for both arms.
    func changes(from old: Self) -> [String: Int] {
        XCTAssertEqual(old.score.pairs.map(\.reference), score.pairs.map(\.reference))
        var fixed = 0, spoiled = 0, recovered = 0, lost = 0
        for (a, b) in zip(old.score.pairs, score.pairs) {
            let before = a.prediction?.zone == a.reference.zone
            let after = b.prediction?.zone == b.reference.zone
            if !before && after { fixed += 1 }
            if before && !after { spoiled += 1 }
            if a.prediction == nil && b.prediction != nil { recovered += 1 }
            if a.prediction != nil && b.prediction == nil { lost += 1 }
        }
        return ["fixed": fixed, "spoiled": spoiled, "recovered": recovered, "lost": lost]
    }
}

final class GuideRetakeProbe: XCTestCase {
    func testRetakes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let jobs = try JSONDecoder().decode([RetakeJob].self, from: Data(contentsOf: root.appendingPathComponent("retakes.json")))
        var rows = [[String: Any]]()
        for job in jobs {
            let folder = URL(fileURLWithPath: job.folder)
            let (scene, input) = try Scene.load(folder)
            XCTAssertEqual(scene.name, job.scene)
            let zones = input.session.setup.zones
            XCTAssertEqual(zones.count, 2)
            var pattern: GuidedPattern?
            var labels = [Hit]()
            if let i = job.first {
                pattern = try XCTUnwrap(GuidedPattern(pair: zones[i], and: zones[1 - i]))
            } else {
                let data = try Data(contentsOf: folder.appendingPathComponent("scene.json"))
                labels = try JSONDecoder().decode(RetakeLabels.self, from: data).labels.map { Hit($0.time, $0.zone, 0) }
            }
            for q in [64, 32] {
                var pipeline = Evaluation()
                pipeline.quantum = q
                pipeline.useArrivalTimes = false
                let onsets = try pipeline.run(input).onsets
                let (kit, accepted) = try scene.learn(input, onsets: onsets, lag: 0)
                let retakes = scene.interrupted(input, onsets: onsets)
                XCTAssertEqual(retakes.map(\.count), accepted)
                func play(_ setup: Setup) throws -> RetakeResult {
                    try RetakeResult(setup, scene: scene, input: input, pipeline: pipeline, pattern: pattern, labels: labels)
                }
                let normal = try play(kit)
                var comparisons = [[String: Any]]()
                let eligible = kit.zones.map { $0.visual?.isScene == true }
                for i in kit.zones.indices where eligible[i] {
                    XCTAssertTrue(retakes[i].complete)
                    XCTAssertEqual(retakes[i].motionCount, 2)
                    var erased = kit, protected = kit
                    retakes[i].apply(to: &erased.zones[i])
                    var expected = kit
                    expected.zones[i].visual = nil
                    XCTAssertTrue(erased == expected, "Interrupted guide must change only one visual profile")
                    XCTAssertFalse(retakes[i].relearn(&protected.zones[i]))
                    XCTAssertTrue(protected == kit, "Rejected retake must preserve the complete setup")
                    let old = try play(erased)
                    let current = try play(protected)
                    XCTAssertTrue(current.hits == normal.hits, "Protected replay changed the original note trace")
                    comparisons.append(["side": i, "interrupted": old.counts, "protected": current.counts,
                                        "changes": current.changes(from: old)])
                }
                rows.append(["scene": job.scene, "q": q, "accepted": accepted, "eligible": eligible,
                             "ordinary": normal.counts, "comparisons": comparisons])
            }
        }
        let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
        try data.write(to: root.appendingPathComponent("retakes-results.json"), options: .atomic)
    }
}
