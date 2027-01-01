import CouchDrumsCore
import Foundation

/// Study only the regional-motion criterion. A performance prefix is not
/// a finished Pair Check and does not authorize an in-app timing change.
struct PairReplay {
    enum Timing {
        case guide, age(fps: Double), unconditional(Int)
    }
    private(set) var test: [Hit]
    private var review = PairMotionReview()
    private var rerouted = 0
    private(set) var changedOffset = 0
    private(set) var fallback = 0

    init(_ trial: Trial, input: Replay, prompts: [(Int, Double)], delay: Double, span: Range<Double>,
         timing: Timing = .guide) throws {
        test = trial.hits.filter { span.contains($0.time) }
        let setup = input.session.setup
        guard PairTimingTrial.supports(setup) else { return }
        let captures = input.session.frameTimes
        let arrivals = input.session.frameArrivals ?? captures.map { $0 + delay }
        guard input.session.labels.isEmpty, trial.onsets.count == trial.proposals.count,
            captures.count == trial.pairSides.count, captures.count == arrivals.count,
            prompts.allSatisfy({ setup.zones.indices.contains($0.0) && $0.1 < span.lowerBound })
        else { throw BenchError.invalid }
        // Reuse the actual, unranked votes from this run. Feed them to the
        // same bounded live history only as each frame becomes available.
        var history = PairMotionHistory()
        var frameIndex = 0
        func advance(until deadline: Double, reviewing: Bool) {
            while frameIndex < arrivals.count, arrivals[frameIndex] <= deadline {
                history.append(capture: captures[frameIndex], delivery: arrivals[frameIndex],
                               side: trial.pairSides[frameIndex], reviewing: reviewing)
                frameIndex += 1
            }
        }
        var ages = Array(repeating: [Double](), count: 4)
        for (pad, time) in prompts where review.accepted[pad] < 4 {
            advance(until: time, reviewing: true)
            review.observe(pad, at: time, history: history)
            if case .age = timing {
                for k in 1...3 where history.side(at: time, framesBack: k) != nil {
                    ages[k].append(arrivals[frameIndex - 1] - captures[frameIndex - 1 - k])
                }
            }
        }
        let shift: Int
        if case let .unconditional(k) = timing { shift = k }
        else if let k = review.framesBack { shift = k }
        else { return }
        let samples = ages[shift].sorted()
        func offset() -> Int {
            guard case let .age(fps) = timing else { return shift }
            guard samples.count >= 6, frameIndex > 0 else { return 0 }
            let target = (samples[(samples.count - 1) / 2] + samples[samples.count / 2]) / 2
            // At publication the camera knows the latest delivery time,
            // but not when the next mic crossing will occur.
            let last = frameIndex - 1
            var best = 0, error = Double.infinity
            for k in 0...min(last, 3) {
                let distance = abs(arrivals[last] - captures[last - k] - target)
                if distance + 1e-12 < error { error = distance; best = k }
            }
            return error <= 0.5 / fps ? best : 0
        }

        var cursor = 0
        for (t, raw) in zip(trial.onsets, trial.proposals) where span.contains(t) {
            advance(until: t, reviewing: false)
            let back = offset()
            if back != shift { changedOffset += 1 }
            if back == 0 { fallback += 1 }
            let routed = history.route(raw, at: t, framesBack: back)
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
