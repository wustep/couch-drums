import XCTest
@testable import CouchDrumsCore

final class MixedPairTests: XCTestCase {
    private let setup = Setup.tablePair
    private var pair: GuidedPattern {
        GuidedPattern(pair: setup.zones[0], and: setup.zones[1])!
    }

    func testBothOrdersKeepTheSameTimingAndPerPadNumbers() throws {
        for i in 0...1 {
            let a = setup.zones[i], b = setup.zones[1-i]
            let current = try XCTUnwrap(GuidedPattern(pair: a, and: b))
            let previous = try XCTUnwrap(GuidedPattern(alternating: a, and: b))
            XCTAssertEqual(current.prompts.map(\.zone), [a.id, b.id, a.id, b.id, a.id, a.id, b.id, b.id])
            XCTAssertEqual(current.prompts.map(\.time), previous.prompts.map(\.time))
            XCTAssertEqual(current.restStart, previous.restStart)
            XCTAssertEqual(current.duration, previous.duration)
            XCTAssertEqual(current.radius, previous.radius)
            XCTAssertEqual(current.prompts.indices.map(current.repetition), [1, 1, 2, 2, 3, 4, 3, 4])
        }
        XCTAssertNil(GuidedPattern(pair: setup.zones[0], and: setup.zones[0]))
        let quick = GuidedPattern(playtest: setup, quick: true)
        XCTAssertEqual(quick.prompts.indices.map(quick.repetition), [1, 2, 1, 2])
    }

    private func flipped(_ i: Int) -> String {
        pair.prompts[i].zone == setup.zones[0].id ? setup.zones[1].id : setup.zones[0].id
    }

    // A qualifying first check. Give the proposed correction perfect
    // guide votes so the repeat has to supply the independent evidence.
    private func offer() throws -> PairTimingTrial {
        let p = pair
        var history = PairMotionHistory()
        var notes = p.prompts
        for (i, cue) in p.prompts.enumerated() {
            let pad = cue.zone == setup.zones[0].id ? 0 : 1
            for k in (0...3).reversed() {
                let t = cue.time - 0.01 - 0.033 * Double(k)
                history.append(capture: t - 0.02, delivery: t, side: k == 1 ? pad : 1-pad, reviewing: true)
            }
            notes[i].zone = flipped(i)
        }
        return try XCTUnwrap(PairTimingTrial(setup: setup, pattern: p, responses: notes,
                                              elapsed: p.duration, start: 0, history: history))
    }

    private func comparison(old: Set<Int>, new: Set<Int>, shuffle: Bool = false) throws -> PairTimingComparison {
        let p = pair
        var ordinary = p.prompts, played = p.prompts
        for i in old { ordinary[i].zone = flipped(i) }
        for i in new { played[i].zone = flipped(i) }
        for i in p.prompts.indices {
            played[i].time += i.isMultiple(of: 2) ? p.radius : -p.radius
            ordinary[i].time = played[i].time
        }
        let order = shuffle ? [1, 7, 3, 2, 6, 0, 4, 5] : Array(p.prompts.indices)
        return try XCTUnwrap(PairTimingComparison(
            pattern: p, played: order.map { played[$0] }, uncorrected: order.map { ordinary[$0] }, elapsed: p.duration))
    }

    func testRequestedPadDefinesTheTransitionEvenWhenResponsesArriveOutOfOrder() throws {
        let a = try comparison(old: [0, 1, 3, 4, 5], new: [1])
        let b = try comparison(old: [0, 1, 3, 4, 5], new: [1], shuffle: true)
        XCTAssertEqual(a, b)
        XCTAssertEqual([a.repeats.prompts, a.repeats.ordinary, a.repeats.earlier], [2, 1, 2])
        XCTAssertEqual([a.switches.prompts, a.switches.ordinary, a.switches.earlier], [5, 2, 4])
        XCTAssertEqual(a.fixed, 4) // Includes the first cue.
        XCTAssertTrue(try offer().canKeep(a))
    }

    func testGainsOnBothPadsAloneAreInsufficient() throws {
        let trial = try offer()
        for decision in [
            try comparison(old: [0, 1, 2, 3, 4, 6], new: []),
            try comparison(old: [0, 1, 2, 3, 4, 6], new: [5, 7]),
            try comparison(old: [5, 7], new: []),
            try comparison(old: [0, 1, 2, 3, 5], new: [7]),
        ] {
            XCTAssertTrue(decision.helpedBoth)
            XCTAssertTrue(trial.improved(decision.earlier))
            XCTAssertFalse(trial.canKeep(decision))
        }
        // Earlier motion can improve each transition type on only one pad.
        let one = try comparison(old: [2, 5], new: [])
        XCTAssertTrue(one.helpedBothTransitions)
        XCTAssertFalse(trial.canKeep(one))
        XCTAssertTrue(try trial.canKeep(comparison(old: Set(0..<8), new: [])))
    }

    func testAnyRuleUsingOnlyTheLastOneOrTwoRequestedPadsFails() throws {
        let trial = try offer()
        let order = pair.prompts.map { $0.zone == setup.zones[0].id ? 0 : 1 }
        for depth in [1, 2] {
            // Grant correct predictions before enough history exists,
            // and let the ordinary camera get every response wrong.
            for table in 0..<(1 << (1 << depth)) {
                let wrong = Set((depth..<8).filter { index in
                    let history = order[(index-depth)..<index].reduce(0) { 2*$0 + $1 }
                    return ((table >> history) & 1) != order[index]
                })
                let result = try comparison(old: Set(0..<8), new: wrong)
                XCTAssertFalse(trial.canKeep(result), "history \(depth) table \(table)")
            }
        }
    }
}
