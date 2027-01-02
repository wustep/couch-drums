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
    struct Sample {
        let time: Double
        let vector: [Float]
        let observation: SceneMotion.Observation?
    }
    private var examples = [Sample]()
    public func collect(_ index: Int?) {
        lock.lock()
        defer { lock.unlock() }
        learning = index
        examples = []
    }
    public func example(at time: Double) -> [Float]? {
        sample(at: time)?.vector
    }
    func sample(at time: Double) -> Sample? {
        lock.lock()
        defer { lock.unlock() }
        return examples.last(where: { $0.time <= time && time - $0.time < 0.15 })
    }
    public init(_ setup: Setup) {
        tracker = MotionTracker(setup)
        lag = setup.lag
        lookAhead = setup.lookAhead
    }
    /// `keepingView` carries the camera's shift over an edit that leaves every outline alone.
    public func reset(_ setup: Setup, keepingView: Bool = false) -> Int {
        lock.lock()
        defer { lock.unlock() }
        tracker = keepingView ? MotionTracker(setup, following: tracker) : MotionTracker(setup)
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
        var result = tracker.process(frame, lag: max(0, age - lookAhead))
        result.cameraGone = tracker.cameraGone
        if let learning, let vector = tracker.visualExample(zone: learning) {
            examples.append(Sample(time: arrival, vector: vector,
                                   observation: tracker.guideObservation(lag: max(0, age - lookAhead))))
            examples.removeAll { arrival - $0.time > 0.4 }
            // Bound memory even if the camera repeats a delivery timestamp.
            if examples.count > 128 { examples.removeFirst(examples.count - 128) }
        }
        return (generation, result, tracker.seen)
    }
}
