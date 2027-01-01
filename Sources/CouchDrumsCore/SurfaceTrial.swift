/// A control-queue decision at the mic crossing. Only the time and pad
/// indices enter the comparison. Neither the sound nor its features do.
public struct SurfaceDecision: Equatable, Sendable {
    public let time: Double
    public let camera, assisted: [Int]

    public init(time: Double, camera: [Int], assisted: [Int]) {
        self.time = time
        self.camera = camera
        self.assisted = assisted
    }
}

/// Try the existing acoustic route for one repeat. The camera alternative
/// uses exactly the same deadline as the live surface router.
public struct SurfaceTrial: Equatable, Sendable {
    public let baseline: CheckReview
    private let pads: [String]

    public init?(report: CheckReview, setup: Setup) {
        guard PairTimingTrial.supports(setup), setup.learnedSurfaces == 2,
            report.finished, !report.isScrapeCheck, report.restDuration > 0, report.restHits == 0,
            report.score.prompts == 8, report.score.hits == 8, report.score.extras == 0,
            report.score.correct <= 6, report.rows.count == 2,
            report.rows.allSatisfy({ $0.prompts == 4 }),
            Set(report.rows.map(\.id)) == Set(setup.zones.map(\.id))
        else { return nil }
        baseline = report
        pads = setup.zones.map(\.id)
    }

    /// A clean rendered score alone could hide a silent crossing, a late
    /// impact or a stale decision. Match each actual mic note to its route.
    public func compare(
        pattern: GuidedPattern, played: [Hit], elapsed: Double, start: Double,
        decisions: [SurfaceDecision], input: MicComparison?
    ) -> PairRouteComparison? {
        guard let comparison = Self.compare(pads: pads, pattern: pattern, played: played, elapsed: elapsed,
                                             start: start, decisions: decisions, input: input),
            comparison.candidate.rows.map(\.id) == baseline.rows.map(\.id),
            comparison.candidate.restDuration == baseline.restDuration else { return nil }
        return comparison
    }

    static func compare(
        pads: [String], pattern: GuidedPattern, played: [Hit], elapsed: Double, start: Double,
        decisions: [SurfaceDecision], input: MicComparison?
    ) -> PairRouteComparison? {
        guard input?.confirms(played) == true, decisions.count == played.count else { return nil }
        let notes = played.sorted { $0.time < $1.time }
        var camera = [Hit]()
        for (event, note) in zip(decisions, notes) {
            guard event.time - start == note.time,
                event.camera.count == 1, let a = event.camera.first, pads.indices.contains(a),
                event.assisted.count == 1, let b = event.assisted.first, pads.indices.contains(b),
                pads[b] == note.zone else { return nil }
            camera.append(Hit(note.time, pads[a], note.velocity))
        }
        guard let comparison = PairRouteComparison(
            pattern: pattern, played: notes, uncorrected: camera, elapsed: elapsed),
            comparison.repeats.prompts == 2, comparison.switches.prompts == 5 else { return nil }
        return comparison
    }

    public enum Issue: Equatable, Sendable {
        case spoiled, unchanged, oneFix, weakPad, firstCheck
    }

    public func issue(_ comparison: PairRouteComparison) -> Issue? {
        if comparison.spoiled > 0 { return .spoiled }
        if comparison.fixed == 0 { return .unchanged }
        if comparison.fixed < 2 { return .oneFix }
        let result = comparison.candidate
        if result.rows.contains(where: { $0.correct < 3 }) { return .weakPad }
        guard result.score.correct > baseline.score.correct,
            zip(result.rows, baseline.rows).allSatisfy({ $0.id == $1.id && $0.correct >= $1.correct })
        else { return .firstCheck }
        return nil
    }
}
