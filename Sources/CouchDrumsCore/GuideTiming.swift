import Foundation

/// Camera evidence from learning both pads of a two-pad setup. The guide knows
/// which pad each tap was meant for, so a player does not have to fail a whole
/// check before the app notices that an earlier picture told the pads apart.
///
/// This holds numbers from the current camera view and never changes playback.
/// An offer still has to pass the same-tap comparison before it can be used.
public struct GuideTiming {
    private struct Pad {
        let guide: SurfaceGuide
        let votes: PairMotionReview
    }

    private var layout: Setup
    private var history = PairMotionHistory()
    private var learning: (pad: Int, votes: PairMotionReview)?
    private var learned = [Int: Pad]()

    public init?(setup: Setup) {
        guard PairTimingTrial.supports(setup) else { return nil }
        layout = Self.withoutGuides(setup)
    }

    /// Learning a pad changes only its guide. Moving an outline or changing a
    /// control makes the earlier taps describe a different setup.
    public func describes(_ setup: Setup) -> Bool { Self.withoutGuides(setup) == layout }
    /// The votes come from the camera, so a more sensitive mic keeps them.
    public mutating func adopt(threshold: Float) { layout.threshold = threshold }

    private static func withoutGuides(_ setup: Setup) -> Setup {
        var bare = setup
        for i in bare.zones.indices { bare.zones[i].forgetGuide() }
        return bare
    }

    /// Start six taps on one pad. A cancelled or rejected retake leaves the
    /// evidence for that pad's existing guide alone.
    public mutating func begin(_ pad: Int) {
        guard layout.zones.indices.contains(pad) else { return }
        learning = (pad, PairMotionReview())
    }

    public mutating func append(capture: Double, delivery: Double, side: Int?) {
        guard learning != nil else { return }
        history.append(capture: capture, delivery: delivery, side: side, reviewing: true)
    }

    /// Call once for each tap the guide accepted, after its frames arrived.
    public mutating func tap(at time: Double) {
        guard let pad = learning?.pad else { return }
        learning?.votes.observe(pad, at: time, history: history)
    }

    public mutating func finish(_ guide: SurfaceGuide) {
        guard let learning, guide.complete else { return }
        learned[learning.pad] = Pad(guide: guide, votes: learning.votes)
        self.learning = nil
    }

    /// Both signals must agree. The votes say an earlier picture matched the
    /// requested pads and the latest one did not. The review says the app's own
    /// choice missed them too. Votes alone would offer a change to setups that
    /// the learned guides already handle.
    func evidence(in setup: Setup) -> (framesBack: Int, earlierCorrect: Int)? {
        guard PairTimingTrial.supports(setup), describes(setup),
            let first = learned[0], let second = learned[1]
        else { return nil }
        let votes = first.votes.merging(second.votes)
        guard let best = votes.framesBack,
            [(0, first), (1, second)].allSatisfy({ i, pad in
                pad.guide.review(in: setup, index: i)?.missedMost == true
            })
        else { return nil }
        return (best, votes.votes[best].reduce(0, +))
    }
}
