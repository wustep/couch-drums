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

    /// With only two pads the player can check both without accusing
    /// either one of stealing taps. Keep the majority test for naming a
    /// rival, including in layouts with more than two pads.
    public func weakPair(in setup: Setup) -> String? {
        guard conflict == nil, total >= 4, correct * 2 <= total, setup.trigger == .fused,
            setup.zones.count == 2,
            setup.zones.allSatisfy({ !$0.cameraOnly && $0.visual?.isScene == true }),
            setup.zones.contains(where: { $0.id == target })
        else { return nil }
        return setup.zones.first { $0.id != target }?.id
    }
}
