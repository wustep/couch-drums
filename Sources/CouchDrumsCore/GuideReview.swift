/// A calibration check on the learned camera classifier. The six individual
/// examples never enter a saved setup. Counts stay local to the guide review.
public struct GuideReview: Equatable, Sendable {
    public let target: String
    public let total: Int
    public let correct: Int
    public let uncertain: Int
    public let wrong: [String: Int]

    init(target: String, results: [String?]) {
        self.target = target
        total = results.count
        correct = results.filter { $0 == target }.count
        uncertain = results.filter { $0 == nil }.count
        wrong = results.compactMap { $0 }.filter { $0 != target }.reduce(into: [:]) { counts, id in
            counts[id, default: 0] += 1
        }
    }

    /// Require a strict majority for one rival, counting inconclusive taps
    /// in the denominator. This prevents a tie or a single miss naming a pad.
    public var conflict: String? {
        wrong.first { $0.value > total / 2 }?.key
    }
}
