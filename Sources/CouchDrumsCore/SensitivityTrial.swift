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
            && (report.restHits > 0 || (score.extras >= 2 && score.correct == score.hits))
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

    public func improved(_ result: CheckReview) -> Bool {
        let before = baseline.score, after = result.score
        guard result.finished, result.restDuration == baseline.restDuration,
            result.rows.map(\.id) == baseline.rows.map(\.id),
            result.rows.map(\.prompts) == baseline.rows.map(\.prompts),
            zip(result.rows, baseline.rows).allSatisfy({ $0.missed <= $1.missed && $0.wrong <= $1.wrong }),
            after.extras <= before.extras, result.restHits <= baseline.restHits
        else { return false }
        switch direction {
        case .more: return after.hits > before.hits && after.correct > before.correct
        case .less: return after.extras < before.extras
        }
    }
}
