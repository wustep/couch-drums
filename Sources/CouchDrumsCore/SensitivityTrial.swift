/// A one-check change to microphone sensitivity. The saved setup stays
/// untouched until a player accepts an improved, completed comparison.
public struct SensitivityTrial: Equatable, Sendable {
    public enum Direction: Equatable, Sendable {
        case more, less

        public func threshold(from original: Float) -> Float? {
            guard (0.001...0.2).contains(original) else { return nil }
            let candidate = self == .more ? max(0.001, original / 2) : min(0.2, original * 2)
            return candidate == original ? nil : candidate
        }
    }

    public let direction: Direction
    public let baseline: CheckReview
    public let original, threshold: Float

    public init?(report: CheckReview, setup: Setup) {
        let score = report.score
        guard report.finished, score.prompts >= 4, score.hits > 0, setup.trigger == .fused,
            !setup.zones.contains(where: \.cameraOnly),
            report.rows.allSatisfy({ row in setup.zones.contains { $0.id == row.id } })
        else { return nil }
        if score.prompts - score.hits >= 2 && score.extras == 0 {
            direction = .more
        } else if score.hits == score.prompts
            && (report.isScrapeCheck ? report.slideHits > 0
                : report.restHits > 0 || (score.extras >= 2 && score.correct == score.hits))
        {
            direction = .less
        } else {
            return nil
        }
        guard let value = direction.threshold(from: setup.threshold) else { return nil }
        baseline = report
        original = setup.threshold
        threshold = value
    }

    public enum Issue: Equatable, Sendable {
        case incomplete, missedPad, wrongPad, moreDuringRest, moreExtras, noRecovery, noReduction
        case noSlideReduction, extraWhileTapping
        case microphone(MicComparison.Issue)
    }

    public func improved(_ result: CheckReview) -> Bool {
        noteIssue(result) == nil
    }

    /// The audible repeat must beat the first check, and both mic
    /// settings must have seen the same repeat all the way through rest.
    public func issue(_ result: CheckReview, comparison: MicComparison?) -> Issue? {
        guard let comparison, comparison.usual.prompts == result.score.prompts,
              comparison.isScrapeCheck == baseline.isScrapeCheck else { return .incomplete }
        if let issue = comparison.issue(for: direction) { return .microphone(issue) }
        if let issue = noteIssue(result) { return issue }
        // An ordinary check can lose a light tap OR remove a stray sound
        // before a good tap. Ask the player only after every hard check passes.
        if comparison.shiftedAttack != nil { return .microphone(.differentAttack) }
        return nil
    }

    private func noteIssue(_ result: CheckReview) -> Issue? {
        let before = baseline.score, after = result.score
        guard result.finished, result.restDuration == baseline.restDuration,
            result.isScrapeCheck == baseline.isScrapeCheck, result.slideDuration == baseline.slideDuration,
            result.rows.map(\.id) == baseline.rows.map(\.id),
            result.rows.map(\.prompts) == baseline.rows.map(\.prompts)
        else { return .incomplete }
        let pads = zip(result.rows, baseline.rows)
        if pads.contains(where: { $0.missed > $1.missed }) { return .missedPad }
        if pads.contains(where: { $0.wrong > $1.wrong }) { return .wrongPad }
        if result.restHits > baseline.restHits { return .moreDuringRest }
        if baseline.isScrapeCheck {
            if direction == .less && result.slideHits >= baseline.slideHits { return .noSlideReduction }
            if after.extras - result.slideHits - result.restHits > before.extras - baseline.slideHits - baseline.restHits {
                return .extraWhileTapping
            }
        }
        if after.extras > before.extras { return .moreExtras }
        switch direction {
        case .more: return after.hits > before.hits && after.correct > before.correct ? nil : .noRecovery
        case .less: return after.extras < before.extras ? nil : .noReduction
        }
    }
}
