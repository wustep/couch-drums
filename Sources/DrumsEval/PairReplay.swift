import CouchDrumsCore
import Foundation

/// Study only the regional-motion criterion. A performance prefix is not
/// a finished Pair Check and does not authorize an in-app timing change.
struct PairReplay {
    private var test: [Hit]
    private var review = PairMotionReview()
    private var rerouted = 0

    init(_ trial: Trial, input: Replay, prompts: [(Int, Double)], delay: Double, span: Range<Double>) throws {
        test = trial.hits.filter { span.contains($0.time) }
        let setup = input.session.setup
        guard PairTimingTrial.supports(setup) else { return }
        guard input.session.labels.isEmpty, trial.onsets.count == trial.proposals.count,
            prompts.allSatisfy({ setup.zones.indices.contains($0.0) && $0.1 < span.lowerBound })
        else { throw BenchError.invalid }
        // These regional votes precede learned ranking and use the original
        // camera geometry. Keep one continuous history, even across the cut.
        let camera = LiveAnalyzer(setup)
        var history = PairMotionHistory()
        var frameIndex = 0
        func advance(until deadline: Double, reviewing: Bool) {
            while frameIndex < input.session.frameTimes.count {
                let arrival = input.session.frameTimes[frameIndex] + delay
                guard arrival <= deadline else { break }
                let frame = input.frame(frameIndex)
                let (_, result, _) = camera.analyze(frame, arrival: arrival)
                history.append(capture: frame.time, delivery: arrival, side: result.pairSide, reviewing: reviewing)
                frameIndex += 1
            }
        }
        for (pad, time) in prompts where review.accepted[pad] < 4 {
            advance(until: time, reviewing: true)
            review.observe(pad, at: time, history: history)
        }
        guard let shift = review.framesBack else { return }

        var cursor = 0
        for (t, raw) in zip(trial.onsets, trial.proposals) where span.contains(t) {
            advance(until: t, reviewing: false)
            let routed = history.route(raw, at: t, framesBack: shift)
            guard routed.zones.count == raw.zones.count,
                  raw.zones.count == 1 || routed.zones == raw.zones else { throw BenchError.invalid }
            for (from, to) in zip(raw.zones, routed.zones) {
                guard cursor < test.count, test[cursor].time == t, test[cursor].zone == setup.zones[from].id
                else { throw BenchError.invalid }
                if from != to {
                    rerouted += 1
                    test[cursor].zone = setup.zones[to].id
                }
                cursor += 1
            }
        }
        guard cursor == test.count else { throw BenchError.invalid }
    }

    func report(against original: Score) throws -> [String: Any] {
        let scored = Score(reference: original.pairs.map(\.reference), predicted: test)
        var fixed = 0, spoiled = 0
        for (a, b) in zip(original.pairs, scored.pairs) {
            guard a.reference == b.reference else { throw BenchError.invalid }
            let before = a.reference.zone == a.prediction?.zone
            let after = b.reference.zone == b.prediction?.zone
            if !before && after { fixed += 1 }
            if before && !after { spoiled += 1 }
        }
        guard scored.detected == original.detected, scored.matched == original.matched,
              scored.correctZone == original.correctZone + fixed - spoiled else { throw BenchError.invalid }
        func pair(_ values: [Int]) -> String { values.map(String.init).joined(separator: "|") }
        var result: [String: Any] = [
            "used": pair(review.accepted), "eligible": review.complete ? 1 : 0, "reversed": pair(review.reversed),
            "shift": review.framesBack ?? 0, "corrected": scored.correctZone, "fixed": fixed, "spoiled": spoiled,
            "rerouted": rerouted,
        ]
        for k in review.votes.indices { result["frame_\(k)"] = pair(review.votes[k]) }
        return result
    }
}
