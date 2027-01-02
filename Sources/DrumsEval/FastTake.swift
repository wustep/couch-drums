#if CURRENT_REPLAY
import CouchDrumsCore
import Foundation

/// Score the fast phrases of one recorded take. Learn the two pads again from
/// its raw guide taps, because a saved guide only fits the camera features it
/// was made with. Notes outside the labelled phrases have no known pad and do
/// not count. Labels exist only where the live mic heard every tap, so this
/// measures pad choice and not missed taps.
struct FastTake {
    let accepted: [Int]
    let expected: Int, heard: Int, live: Int, saved: Int, relearned: Int, extras: Int

    init(_ replay: Replay, quantum: Int) throws {
        guard let play = replay.session.playtest, let phrases = play.phrases, let cut = play.freePlayStart else {
            throw BenchError.invalid
        }
        let labels = phrases.flatMap(\.notes)
        let spans = phrases.compactMap { phrase in
            phrase.notes.first.map { $0.time - 0.05...phrase.notes.last!.time + 0.05 }
        }
        var pipeline = Evaluation()
        pipeline.quantum = quantum
        var take = replay
        // Compare camera choices only. Acoustic profiles belong to another route.
        take.session.setup.useSurfaceAudio = nil
        take.session.setup.lookAhead = 0
        for i in take.session.setup.zones.indices { take.session.setup.zones[i].acoustic = nil }
        func score(_ input: Replay) throws -> Score {
            let notes = try pipeline.run(input).hits.filter { hit in spans.contains { $0.contains(hit.time) } }
            return Score(reference: labels, predicted: notes)
        }
        let before = try score(take)
        let pads = Set(replay.session.labels.map(\.zone))
        let indices = take.session.setup.zones.indices.filter { pads.contains(take.session.setup.zones[$0].id) }
        for i in indices { take.session.setup.zones[i].visual = nil }
        let onsets = try pipeline.run(take).onsets.filter { $0 + 0.005 < cut }
        let counts = try learnFromSingles(&take, dev: replay.session.labels, onsets: onsets,
                                          lag: take.session.setup.lag, arrivals: take.session.frameArrivals).counts
        let after = try score(take)
        accepted = indices.map { counts[$0] }
        expected = labels.count
        live = phrases.map(\.right).reduce(0, +)
        (heard, saved, relearned) = (after.matched, before.correctZone, after.correctZone)
        extras = after.detected - after.matched
    }

    var finishedGuide: Bool { accepted.count == 2 && accepted.allSatisfy { $0 == 6 } }
}

func reportFastTake(_ replay: Replay) throws {
    guard let phrases = replay.session.playtest?.phrases, !phrases.isEmpty else {
        print("No phrase was heard in full, so there are no fast labels to score.")
        return
    }
    print("Fast phrases · \(phrases.count) of 2 labelled · camera pad choice only")
    for quantum in [64, 32] {
        let take = try FastTake(replay, quantum: quantum)
        print("\(quantum) frames · live \(take.live)/\(take.expected) · setup as saved \(take.saved)/\(take.expected) · " +
              (take.finishedGuide ? "relearned \(take.relearned)/\(take.expected)"
               : "guide unfinished, \(take.accepted.map(String.init).joined(separator: " and ")) of 6 taps") +
              " · heard \(take.heard) · \(take.extras) extra")
    }
}
#endif
