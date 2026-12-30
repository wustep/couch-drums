import Foundation

/// Prompts are intentions. The live check scores the first response in a
/// disjoint window, without feeding the requested zone to the classifier.
public struct PromptScore: Codable, Equatable, Sendable {
    public private(set) var prompts = 0
    public private(set) var hits = 0
    public private(set) var correct = 0
    public private(set) var extras = 0

    public init(pattern: GuidedPattern, responses: [Hit], elapsed: Double) {
        let end = min(elapsed, pattern.freePlayStart ?? pattern.duration)
        let closed = pattern.prompts.prefix { $0.time + pattern.radius <= end }
        prompts = closed.count
        // Hold the open window out of all four counters until it closes.
        let next = pattern.prompts.dropFirst(prompts).first
        let limit = min(end, next.map { $0.time - pattern.radius } ?? end)
        let heard = responses.filter { $0.time >= 0 && $0.time <= limit }
        for cue in closed {
            let attempts = heard.filter { abs($0.time - cue.time) <= pattern.radius }
            guard let first = attempts.min(by: { $0.time < $1.time }) else { continue }
            hits += 1
            // A chord is not a correct single response merely because the
            // requested voice happens to be one of its members.
            if first.zone == cue.zone
                && !attempts.contains(where: { $0.time == first.time && $0.zone != cue.zone })
            {
                correct += 1
            }
        }
        extras = heard.count - hits
    }
}

/// Keep input and output clocks apart, including when assistance or a
/// look-ahead delay is enabled. Times share Session's monotonic origin.
public struct RecordedStrike: Codable, Equatable, Sendable {
    public let zone: String
    public let input, output: Double
    public let microphone: Bool
    public let velocity: Int
    public let peak: Float
}

public struct PlaytestMetadata: Codable, Sendable {
    public var duration: Double
    public var freePlayStart: Double?
    public var missedQueueWrites: Int
    public var events: [RecordedStrike]
    public var score: PromptScore
}

extension Replay {
    /// Keep unlabelled free play for review, but never count it as false
    /// positives in a session replay. Cut all synchronized streams together.
    public func promptedSection() -> Replay {
        guard let end = session.playtest?.freePlayStart else { return self }
        var copy = self
        let n = session.frameTimes.prefix { $0 < end }.count
        copy.session.frameTimes = Array(session.frameTimes.prefix(n))
        copy.session.frameArrivals = session.frameArrivals.map { Array($0.prefix(n)) }
        copy.session.output = session.output.filter { $0.time < end }
        copy.session.labels = session.labels.filter { $0.time < end }
        copy.frames = frames.prefix(n * session.width * session.height)
        let samples = Int((session.rate * end).rounded())
        copy.mic = Array(mic.prefix(samples))
        copy.speaker = Array(speaker.prefix(samples))
        copy.slopes = Array(slopes.prefix(samples))
        copy.session.playtest?.events.removeAll { $0.input >= end }
        copy.session.playtest?.duration = end
        copy.session.playtest?.freePlayStart = nil
        return copy
    }
}
