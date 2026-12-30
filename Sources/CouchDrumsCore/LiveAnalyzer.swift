import Foundation

/// Runs on the camera delegate queue. A lock protects configuration swaps
/// only between UI and video. Neither audio callback touches this object.
public final class LiveAnalyzer {
    private let lock = NSLock()
    private var tracker: MotionTracker
    var model: VisionModel {
        lock.lock()
        defer { lock.unlock() }
        return tracker.model
    }
    private var lag: Double
    private var lookAhead: Double
    private var generation = 0
    private var learning: Int?
    private var examples: [(time: Double, vector: [Float])] = []
    public func collect(_ index: Int?) {
        lock.lock()
        defer { lock.unlock() }
        learning = index
        examples = []
    }
    public func example(at time: Double) -> [Float]? {
        lock.lock()
        defer { lock.unlock() }
        return examples.last(where: { $0.time <= time && time - $0.time < 0.15 })?.vector
    }
    public init(_ setup: Setup) {
        tracker = MotionTracker(setup)
        lag = setup.lag
        lookAhead = setup.lookAhead
    }
    public func reset(_ setup: Setup) -> Int {
        lock.lock()
        defer { lock.unlock() }
        tracker = MotionTracker(setup)
        lag = setup.lag
        lookAhead = setup.lookAhead
        examples = []
        generation += 1
        return generation
    }
    public func analyze(_ frame: GrayFrame, arrival: Double) -> (Int, MotionResult, [Zone]) {
        lock.lock()
        defer { lock.unlock() }
        let age = lag > 0 ? lag : max(0, arrival - frame.time)
        let result = tracker.process(frame, lag: max(0, age - lookAhead))
        if let learning, let vector = tracker.visualExample(zone: learning) {
            examples.append((arrival, vector))
            examples.removeAll { arrival - $0.time > 0.4 }
        }
        return (generation, result, tracker.zones)
    }
}
