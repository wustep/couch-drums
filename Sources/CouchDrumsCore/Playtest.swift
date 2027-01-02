import Foundation

private enum PromptOutcome {
    case missed, correct
    case wrong(String?)
}

/// Prompts are intentions. The live check scores the first response in a
/// disjoint window, without feeding the requested zone to the classifier.
public struct PromptScore: Codable, Equatable, Sendable {
    public private(set) var prompts = 0
    public private(set) var hits = 0
    public private(set) var correct = 0
    public private(set) var extras = 0
    public var missed: Int { prompts - hits }
    /// Another pad played, or more than one.
    public var wrong: Int { hits - correct }
    /// Only the problems that happened, such as "2 missed · 1 extra".
    public var problems: String? {
        let parts = [(missed, "missed"), (wrong, "wrong"), (extras, "extra")].filter { $0.0 > 0 }
        return parts.isEmpty ? nil : parts.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }

    public init(pattern: GuidedPattern, responses: [Hit], elapsed: Double) {
        self.init(pattern: pattern, responses: responses, elapsed: elapsed) { _, _ in }
    }

    fileprivate init(
        pattern: GuidedPattern, responses: [Hit], elapsed: Double,
        report: (String, PromptOutcome) -> Void
    ) {
        let end = min(elapsed, pattern.freePlayStart ?? pattern.duration)
        let closed = pattern.prompts.prefix { $0.time + pattern.radius <= end }
        prompts = closed.count
        // Hold the open window out of all four counters until it closes.
        let next = pattern.prompts.dropFirst(prompts).first
        let openStart = next.map { $0.time - pattern.radius } ?? .infinity
        let heard = responses.filter { $0.time >= 0 && $0.time <= end && $0.time < openStart }
        for cue in closed {
            let window = (cue.time - pattern.radius)...(cue.time + pattern.radius)
            let attempts = heard.filter { window.contains($0.time) }
            guard let first = attempts.min(by: { $0.time < $1.time }) else {
                report(cue.zone, .missed)
                continue
            }
            hits += 1
            // A chord counts as one wrong response. Its other voices remain
            // extras, and the order they arrived in cannot pick a wrong zone.
            if attempts.contains(where: { $0.time == first.time && $0.zone != first.zone }) {
                report(cue.zone, .wrong(nil))
            } else if first.zone == cue.zone {
                correct += 1
                report(cue.zone, .correct)
            } else {
                report(cue.zone, .wrong(first.zone))
            }
        }
        extras = heard.count - hits
    }
}

/// Per-zone results for closed prompts, in order of first appearance.
public struct CheckReview: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let prompts, correct, missed, wrong: Int
        /// Only a unique most frequent single-zone mistake gets a name.
        public let mistakenFor: String?

        fileprivate init(id: String, outcomes: [PromptOutcome]) {
            self.id = id
            prompts = outcomes.count
            var successes = 0
            var misses = 0
            var mistakes = [String: Int]()
            for outcome in outcomes {
                switch outcome {
                case .correct: successes += 1
                case .missed: misses += 1
                case .wrong(let other):
                    if let other { mistakes[other, default: 0] += 1 }
                }
            }
            correct = successes
            missed = misses
            wrong = prompts - correct - missed
            let highest = mistakes.values.max() ?? 0
            let leaders = mistakes.filter { $0.value == highest }
            mistakenFor = leaders.count == 1 ? leaders.keys.first : nil
        }
    }

    public let score: PromptScore
    public let rows: [Row]
    /// Emissions during the observed portion of the rest are also score extras.
    public let restHits: Int
    public let restDuration: Double
    public let isScrapeCheck: Bool
    public let slideHits: Int
    public let slideDuration: Double
    public let finished: Bool
    /// The pad that gains most from learning it again: played as another pad, and right less
    /// than three times in four. A soft tap the mic missed needs other help.
    public func padToRelearn(where allowed: (String) -> Bool) -> String? {
        rows.filter { $0.mistakenFor != nil && $0.correct * 4 < $0.prompts * 3 && allowed($0.id) }
            .min { $0.correct * $1.prompts < $1.correct * $0.prompts }?.id
    }

    public init(pattern: GuidedPattern, responses: [Hit], elapsed: Double) {
        var order = [String]()
        var outcomes = [String: [PromptOutcome]]()
        score = PromptScore(pattern: pattern, responses: responses, elapsed: elapsed) { id, result in
            if outcomes[id] == nil { order.append(id) }
            outcomes[id, default: []].append(result)
        }
        rows = order.map { Row(id: $0, outcomes: outcomes[$0] ?? []) }
        finished = elapsed >= pattern.duration
        let end = min(elapsed, pattern.duration)
        let quietEnd = pattern.slideStart ?? .infinity
        isScrapeCheck = pattern.slideStart != nil
        if let slide = pattern.slideStart, elapsed >= slide {
            slideDuration = end - slide
            slideHits = responses.filter { $0.time >= slide && $0.time <= end }.count
        } else {
            slideDuration = 0
            slideHits = 0
        }
        if let start = pattern.restStart, elapsed >= start {
            restDuration = min(end, quietEnd) - start
            restHits = responses.filter { $0.time >= start && $0.time < quietEnd && $0.time <= end }.count
        } else {
            restDuration = 0
            restHits = 0
        }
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

/// Planned pair and observed replies. Keep the requested pads even if
/// recording stops before either of their prompt windows closes.
public struct RecordedPair: Codable, Sendable {
    public let first, second: String
    public let restStart, plannedDuration: Double
    public let restHits: Int
    public let complete: Bool
}

/// One fast phrase with the right number of taps heard. The pads come from the known
/// order and the times from the mic. A missed tap plus an extra sound also adds up to
/// the right number, so look at the gaps before trusting a badly scored phrase.
public struct RecordedPhrase: Codable, Equatable, Sendable {
    public let notes: [Hit]
    /// The pad each note played during the recording.
    public let played: [String]
    public var right: Int { zip(notes, played).count { $0.zone == $1 } }
}

/// One try at a fast phrase, heard in full or not.
public struct RecordedAttempt: Codable, Equatable, Sendable {
    /// The pads asked for, in playing order.
    public let pads: [String]
    public let start, end: Double
    /// How many taps the mic heard.
    public let heard: Int
}

public struct PlaytestMetadata: Codable, Sendable {
    public var duration: Double
    public var freePlayStart: Double?
    public var missedQueueWrites: Int
    public var events: [RecordedStrike]
    public var score: PromptScore
    public var pair: RecordedPair?
    /// Nil for other takes. Empty if neither phrase was heard in full.
    public var phrases: [RecordedPhrase]?
    /// Nil for other takes and for those saved before round 20.
    public var attempts: [RecordedAttempt]?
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
        copy.session.playtest?.phrases = nil
        copy.session.playtest?.attempts = nil
        return copy
    }
}
