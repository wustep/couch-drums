import Foundation

/// Two short phrases at the player's own speed. The other checks leave most of
/// a second between taps, which hides mistakes that only appear in fast play.
///
/// Nobody can follow a prompt every tenth of a second, so the player repeats a
/// known order and the notes are compared with it by position. That only works
/// when every tap was heard once. A missed or extra note would shift the rest,
/// so a phrase with the wrong count never gets a pad score.
public struct FastCheck: Equatable, Sendable {
    public struct Note: Equatable, Sendable {
        public let zone: String
        public let time: Double
    }

    public struct Phrase: Equatable, Sendable {
        /// 0 is the first pad and 1 the second.
        public let order: [Int]
        public fileprivate(set) var notes: [Note] = []
        /// How many notes the previous attempt had, if it had the wrong number.
        public fileprivate(set) var miscount: Int?

        public var counted: Bool { notes.count == order.count }
        fileprivate var gaps: [Double] { zip(notes, notes.dropFirst()).map { $1.time - $0.time } }
    }

    /// A phrase ends after this much quiet.
    public static let quiet = 0.9
    /// Notes closer together than this reached the right pad 55% of the time in
    /// our real two-pad recordings (eval/ROUND-47.md).
    public static let fastGap = 0.25

    public let pads: [String]
    public private(set) var phrases = [
        Phrase(order: [0, 1, 0, 1, 0, 1, 0, 1]), Phrase(order: [0, 0, 1, 1, 0, 0, 1, 1]),
    ]
    public private(set) var current = 0
    /// Every attempt that has ended, including those with the wrong count.
    public private(set) var attempts = [Attempt]()
    public struct Attempt: Equatable, Sendable {
        public let phrase, heard: Int
        public let end: Double
    }

    public init?(_ first: String, _ second: String) {
        guard first != second else { return nil }
        pads = [first, second]
    }

    public var finished: Bool { current == phrases.count }

    public mutating func observe(_ zone: String, at time: Double) {
        guard !finished, time.isFinite, phrases[current].notes.last.map({ time >= $0.time }) ?? true else { return }
        phrases[current].notes.append(Note(zone: zone, time: time))
    }

    /// Close the phrase once the player stops. Each one gets a second attempt
    /// when the count is wrong, then the check moves on.
    public mutating func advance(to now: Double) {
        guard !finished, let last = phrases[current].notes.last, now - last.time >= Self.quiet else { return }
        attempts.append(Attempt(phrase: current, heard: phrases[current].notes.count, end: now))
        if phrases[current].counted || phrases[current].miscount != nil {
            current += 1
        } else {
            phrases[current].miscount = phrases[current].notes.count
            phrases[current].notes = []
        }
    }

    /// Whether the note at a position reached its pad. Nil when the phrase has
    /// the wrong number of notes.
    public func isRight(_ position: Int, in phrase: Int) -> Bool? {
        let p = phrases[phrase]
        guard p.counted, p.order.indices.contains(position) else { return nil }
        return p.notes[position].zone == pads[p.order[position]]
    }

    public func right(in phrase: Int) -> Int? {
        guard phrases[phrase].counted else { return nil }
        return phrases[phrase].order.indices.count { isRight($0, in: phrase) == true }
    }

    /// Labels for the phrases that have ended with every tap heard.
    public func recorded(from start: Double) -> [RecordedPhrase] {
        phrases.prefix(current).filter(\.counted).map { phrase in
            RecordedPhrase(notes: zip(phrase.order, phrase.notes).map { Hit($1.time - start, pads[$0], 0) },
                           played: phrase.notes.map(\.zone))
        }
    }

    /// Where each attempt lies in the recording and what was asked for. An attempt with
    /// the wrong count has no labels, but its taps are still in the raw sound.
    public func recordedAttempts(from start: Double, playing: Double, until end: Double) -> [RecordedAttempt] {
        let open = finished ? [] : [Attempt(phrase: current, heard: phrases[current].notes.count, end: start + end)]
        var began = playing
        return (attempts + open).map { attempt in
            defer { began = attempt.end - start }
            return RecordedAttempt(pads: phrases[attempt.phrase].order.map { pads[$0] },
                                   start: began, end: max(began, min(end, attempt.end - start)), heard: attempt.heard)
        }
    }

    /// Totals cover counted phrases only.
    public var right: Int { phrases.indices.compactMap { right(in: $0) }.reduce(0, +) }
    public var total: Int { phrases.filter(\.counted).map(\.order.count).reduce(0, +) }

    /// Middle gap between neighbouring notes in the counted phrases.
    public var gap: Double? {
        let gaps = phrases.filter(\.counted).flatMap(\.gaps).sorted()
        guard !gaps.isEmpty else { return nil }
        return gaps.count % 2 == 1 ? gaps[gaps.count / 2] : (gaps[gaps.count / 2 - 1] + gaps[gaps.count / 2]) / 2
    }
    public var wasFast: Bool { gap.map { $0 < Self.fastGap } ?? false }
}
