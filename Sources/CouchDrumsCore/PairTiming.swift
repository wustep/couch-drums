import Foundation

/// Numeric regional votes in camera order. A tie occupies a frame just as
/// a positive vote does. The history holds no pixels or microphone samples.
public struct PairMotionHistory: Sendable {
    public func route(_ raw: Focus, at deadline: Double, framesBack: Int) -> Focus {
        guard raw.zones.count == 1, (1...3).contains(framesBack),
            let index = side(at: deadline, framesBack: framesBack), raw.zones[0] != index || raw.rebound != nil
        else { return raw }
        // Apply the same trial frame to either ordinary choice. The mic
        // callback will know which choice it actually replaced.
        let alternate = raw.rebound.map {
            Focus.Rebound(start: $0.start, fallback: index, evidence: [:],
                          originalPairZone: index == $0.fallback ? nil : $0.fallback, returning: $0.returning)
        }
        return Focus([index], originalPairZone: index == raw.zones[0] ? nil : raw.zones[0], rebound: alternate)
    }

    private struct Frame: Sendable {
        let capture, delivery: Double
        let side: Int?
    }
    private var frames: [Frame] = []
    public init() {}

    /// During the first check keep enough history to review the eight prompts.
    /// During play retain only the few frames needed by the selected offset.
    public mutating func append(capture: Double, delivery: Double, side: Int?, reviewing: Bool) {
        guard capture.isFinite, delivery.isFinite, delivery >= capture, delivery - capture < 0.15 else {
            frames.removeAll(keepingCapacity: true)
            return
        }
        if let last = frames.last, capture <= last.capture || delivery <= last.delivery {
            frames.removeAll(keepingCapacity: true)
            return
        }
        frames.append(Frame(capture: capture, delivery: delivery, side: side))
        let limit = reviewing ? 2048 : 5
        if frames.count > limit { frames.removeFirst(frames.count - limit) }
    }

    public func side(at deadline: Double, framesBack: Int) -> Int? {
        guard (0...3).contains(framesBack),
            let i = frames.lastIndex(where: { $0.delivery <= deadline }),
            i > framesBack, deadline - frames[i].delivery < 0.15
        else { return nil }
        let j = i - framesBack
        guard frames[i].capture - frames[j].capture <= 0.15,
            frames[i].delivery - frames[j].delivery <= 0.15,
            frames[j].capture - frames[j - 1].capture <= 0.15,
            frames[j].delivery - frames[j - 1].delivery <= 0.15,
            let side = frames[j].side, side == 0 || side == 1
        else { return nil }
        return side
    }
}

/// The guide replay and a live Pair check both compare the first four
/// accepted responses on each pad. Only a real second check can authorize use.
public struct PairMotionReview: Sendable {
    public private(set) var accepted = [0, 0]
    public private(set) var reversed = [0, 0]
    public private(set) var votes = Array(repeating: [0, 0], count: 4)
    public var complete: Bool { accepted == [4, 4] }
    public init() {}

    public mutating func observe(_ pad: Int, at time: Double, history: PairMotionHistory) {
        guard accepted.indices.contains(pad), accepted[pad] < 4 else { return }
        accepted[pad] += 1
        for offset in votes.indices {
            guard let side = history.side(at: time, framesBack: offset) else { continue }
            if side == pad { votes[offset][pad] += 1 }
            else if offset == 0 { reversed[pad] += 1 }
        }
    }

    /// Combine two guides, each of which only tapped its own pad.
    func merging(_ other: PairMotionReview) -> PairMotionReview {
        func sum(_ a: [Int], _ b: [Int]) -> [Int] { zip(a, b).map(+) }
        var all = self
        all.accepted = sum(accepted, other.accepted)
        all.reversed = sum(reversed, other.reversed)
        all.votes = zip(votes, other.votes).map(sum)
        return all
    }

    /// Maximize agreement on the weaker pad. Prefer fresher pictures in a tie.
    public var framesBack: Int? {
        guard complete, reversed.allSatisfy({ $0 >= 3 }) else { return nil }
        var best: Int?
        var minimum = 2
        for k in 1...3 {
            let correct = min(votes[k][0], votes[k][1])
            if correct > minimum {
                best = k
                minimum = correct
            }
        }
        return best
    }
}

/// Offer an experiment only when both pads show the same strong reversal.
/// The player must repeat the entire check before using this session's result.
public struct PairTimingTrial: Sendable, Equatable {
    /// The failed check behind this offer. A trial offered by the learning
    /// guide has none and relies on the comparison of the same taps.
    public let baseline: CheckReview?
    public let framesBack: Int
    public let earlierCorrect: Int

    public static func supports(_ setup: Setup) -> Bool {
        setup.trigger == .fused && setup.zones.count == 2 && !setup.zones.contains(where: \.cameraOnly)
            && setup.ensemble != true && setup.useSurfaceAudio != true && setup.lookAhead == 0
    }

    public init?(setup: Setup, pattern: GuidedPattern, responses: [Hit], elapsed: Double,
                 start: Double, history: PairMotionHistory) {
        let report = CheckReview(pattern: pattern, responses: responses, elapsed: elapsed)
        guard Self.supports(setup), pattern.restStart != nil, pattern.slideStart == nil, report.finished, report.score.prompts == 8,
            report.score.hits == 8, report.score.extras == 0, responses.count == 8, report.rows.count == 2,
            report.rows.allSatisfy({ $0.prompts == 4 && $0.wrong >= 3 }),
            responses.allSatisfy({ hit in setup.zones.contains { $0.id == hit.zone } })
        else { return nil }

        var review = PairMotionReview()
        for cue in pattern.prompts {
            let window = (cue.time - pattern.radius)...(cue.time + pattern.radius)
            guard let i = setup.zones.firstIndex(where: { $0.id == cue.zone }),
                let hit = responses.first(where: { window.contains($0.time) })
            else { return nil }
            review.observe(i, at: start + hit.time, history: history)
        }
        guard let best = review.framesBack else { return nil }
        baseline = report
        framesBack = best
        earlierCorrect = review.votes[best].reduce(0, +)
    }

    public init?(setup: Setup, guide: GuideTiming) {
        guard let evidence = guide.evidence(in: setup) else { return nil }
        baseline = nil
        framesBack = evidence.framesBack
        earlierCorrect = evidence.earlierCorrect
    }

    public func improved(_ result: CheckReview) -> Bool {
        guard result.finished, result.score.hits == 8, result.score.extras == 0, result.restHits == 0,
            result.rows.count == 2, result.rows.allSatisfy({ $0.prompts == 4 && $0.correct >= 3 })
        else { return false }
        // Without an earlier check, `canKeep` still requires a gain on both
        // pads over the usual timing on these same taps.
        guard let baseline else { return true }
        guard result.restDuration == baseline.restDuration else { return false }
        return zip(result.rows, baseline.rows).allSatisfy {
            $0.id == $1.id && $0.correct > $1.correct
        }
    }

    public func canKeep(_ comparison: PairTimingComparison) -> Bool {
        comparison.helpedBoth && comparison.helpedBothTransitions && improved(comparison.earlier)
    }
}

/// Source compatibility for the earlier-motion check.
public typealias PairTimingComparison = PairRouteComparison

/// Compare both choices on the very same eight rendered mic attacks.
/// This is independent of the first check, where the player may have
/// used a different strength, hand position or tempo.
public struct PairRouteComparison: Equatable, Sendable {
    /// Group by what the player was asked to do, independent of the
    /// previous prediction. The first tap has no preceding prompt.
    public struct Transitions: Equatable, Sendable {
        public fileprivate(set) var prompts = 0
        public fileprivate(set) var ordinary = 0
        public fileprivate(set) var candidate = 0
        public var earlier: Int { candidate }
        public var improved: Bool { candidate > ordinary }

        fileprivate mutating func add(_ id: String, usual: Hit, played: Hit) {
            prompts += 1
            if usual.zone == id { ordinary += 1 }
            if played.zone == id { candidate += 1 }
        }
    }

    public let repeats, switches: Transitions
    public var helpedBothTransitions: Bool { repeats.improved && switches.improved }
    public let ordinary, candidate: CheckReview
    public var earlier: CheckReview { candidate }
    public let fixed, spoiled: Int
    public var helpedBoth: Bool {
        zip(ordinary.rows, candidate.rows).allSatisfy { $0.correct < $1.correct }
    }

    public init?(pattern: GuidedPattern, played: [Hit], uncorrected: [Hit], elapsed: Double) {
        let ids = Set(pattern.prompts.map(\.zone))
        guard ids.count == 2, pattern.restStart != nil, pattern.prompts.count == 8,
            played.count == 8, uncorrected.count == played.count,
            zip(played, uncorrected).allSatisfy({
                $0.time == $1.time && ids.contains($0.zone) && ids.contains($1.zone)
            })
        else { return nil }
        candidate = CheckReview(pattern: pattern, responses: played, elapsed: elapsed)
        guard candidate.finished, candidate.score.hits == 8, candidate.score.extras == 0 else { return nil }
        ordinary = CheckReview(pattern: pattern, responses: uncorrected, elapsed: elapsed)
        // Responses can arrive out of cue order. Complete one-to-one
        // coverage above lets us order the matched pairs by input time.
        let ordered = zip(played, uncorrected).sorted { $0.0.time < $1.0.time }
        var repeats = Transitions(), switches = Transitions()
        for i in pattern.prompts.indices.dropFirst() {
            let cue = pattern.prompts[i].zone
            let (heard, usual) = ordered[i]
            if cue == pattern.prompts[i - 1].zone {
                repeats.add(cue, usual: usual, played: heard)
            } else {
                switches.add(cue, usual: usual, played: heard)
            }
        }
        self.repeats = repeats
        self.switches = switches
        // With one response per prompt and two pads, every changed vote
        // either fixes or spoils exactly one assignment.
        let changes = zip(played, uncorrected).filter { $0.zone != $1.zone }.count
        let gain = candidate.score.correct - ordinary.score.correct
        fixed = (changes + gain) / 2
        spoiled = changes - fixed
    }
}

/// Recheck a route already in use. The saved choice keeps playing throughout.
/// Only the mixed eight-cue exercise has both switches and repeated pads.
public enum PairAdjustment: Equatable, Sendable {
    case earlierMotion(Int)
    case surfaceAudio

    public init?(setup: Setup, earlierFrames: Int?, pattern: GuidedPattern) {
        guard setup.zones.count == 2,
            let first = setup.zones.first(where: { $0.id == pattern.prompts.first?.zone }),
            let second = setup.zones.first(where: { $0.id != first.id }),
            let pair = GuidedPattern(pair: first, and: second),
            pattern.prompts == pair.prompts, pattern.duration == pair.duration, pattern.restStart == pair.restStart
        else { return nil }
        if let earlierFrames {
            guard (1...3).contains(earlierFrames), PairTimingTrial.supports(setup) else { return nil }
            self = .earlierMotion(earlierFrames)
        } else {
            var camera = setup
            camera.useSurfaceAudio = false
            guard setup.useSurfaceAudio == true, setup.learnedSurfaces == 2, PairTimingTrial.supports(camera)
            else { return nil }
            self = .surfaceAudio
        }
    }

    public func compare(
        setup: Setup, pattern: GuidedPattern, played: [Hit], elapsed: Double, start: Double,
        ordinary: [Hit], decisions: [SurfaceDecision], input: MicComparison?
    ) -> PairRouteComparison? {
        switch self {
        case .earlierMotion(let frames):
            guard PairAdjustment(setup: setup, earlierFrames: frames, pattern: pattern) == self,
                input?.confirms(played) == true, decisions.isEmpty else { return nil }
            return PairRouteComparison(pattern: pattern, played: played, uncorrected: ordinary, elapsed: elapsed)
        case .surfaceAudio:
            guard PairAdjustment(setup: setup, earlierFrames: nil, pattern: pattern) == self,
                ordinary.isEmpty else { return nil }
            return SurfaceTrial.compare(pads: setup.zones.map(\.id), pattern: pattern, played: played, elapsed: elapsed,
                                        start: start, decisions: decisions, input: input)
        }
    }
}
