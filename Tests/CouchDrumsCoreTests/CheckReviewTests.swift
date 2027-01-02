import XCTest

@testable import CouchDrumsCore

final class CheckReviewTests: XCTestCase {
    private func pair() throws -> GuidedPattern {
        var first = Setup.starter.zones[1]
        var second = Setup.starter.zones[0]
        first.id = "right"
        second.id = "left"
        second.instrument = first.instrument
        second.name = first.name
        return try XCTUnwrap(GuidedPattern(alternating: first, and: second))
    }

    func testAlternatesByIdentityEvenForTheSameSoundAndName() throws {
        let pattern = try pair()
        XCTAssertEqual(pattern.prompts.map(\.zone), Array(repeating: ["right", "left"], count: 4).flatMap { $0 })
        XCTAssertEqual(pattern.repetitions, 4)
        XCTAssertEqual(pattern.radius, 0.3)
        XCTAssertNil(pattern.freePlayStart)
        for (index, cue) in pattern.prompts.enumerated() {
            XCTAssertEqual(cue.time, 1.5 + 0.8 * Double(index), accuracy: 1e-10)
        }
        XCTAssertEqual(try XCTUnwrap(pattern.restStart), 7.9, accuracy: 1e-10)
        XCTAssertEqual(pattern.duration, 9.9, accuracy: 1e-10)

        let first = Setup.starter.zones[0]
        var other = Setup.starter.zones[1]
        other.id = first.id
        XCTAssertNil(GuidedPattern(alternating: first, and: other))
    }

    func testAnOpenPromptContributesNeitherAResultNorAnExtra() throws {
        let pattern = try pair()
        let cues = pattern.prompts
        let notes = [Hit(-1, "before", 80), Hit(0.5, "extra", 80), cues[0], cues[1]]
        let first = CheckReview(pattern: pattern, responses: notes, elapsed: cues[0].time)
        XCTAssertTrue(first.rows.isEmpty)
        XCTAssertEqual(first.score.extras, 1)
        let second = CheckReview(pattern: pattern, responses: notes, elapsed: cues[1].time)
        XCTAssertEqual(second.rows.map(\.id), ["right"])
        XCTAssertEqual(second.rows.first?.correct, 1)
        XCTAssertEqual(second.score.extras, 1)
        XCTAssertFalse(second.finished)
        let closed = CheckReview(pattern: pattern, responses: notes, elapsed: cues[1].time + pattern.radius)
        XCTAssertEqual(closed.rows.map(\.id), ["right", "left"])
        XCTAssertEqual(closed.score.correct, 2)
    }

    func testFirstResponseWinsAndOnlyAUniqueWrongZoneGetsNamed() throws {
        let pattern = try pair()
        let cues = pattern.prompts
        let notes = [
            cues[0], Hit(cues[0].time - 0.1, "left", 60), Hit(cues[1].time, "right", 60),
            Hit(cues[2].time, "third", 60), Hit(cues[3].time, "third", 60),
            Hit(cues[4].time, "left", 60), cues[5], cues[6],
        ]
        let review = CheckReview(pattern: pattern, responses: notes, elapsed: pattern.duration)
        XCTAssertEqual(review.rows.map(\.id), ["right", "left"])
        XCTAssertEqual(review.rows.map(\.prompts), [4, 4])
        XCTAssertEqual(review.rows.map(\.correct), [1, 1])
        XCTAssertEqual(review.rows.map(\.wrong), [3, 2])
        XCTAssertEqual(review.rows.map(\.missed), [0, 1])
        XCTAssertEqual(review.rows[0].mistakenFor, "left")
        XCTAssertNil(review.rows[1].mistakenFor)
        XCTAssertEqual(review.score.extras, 1)
    }

    func testRelearnIsSuggestedOnlyForAPadOftenTakenForAnother() throws {
        let pattern = try pair()
        /// Play every cue, except that the first few on each pad go to the other one.
        func review(right: Int, left: Int, missing: Bool = false) -> CheckReview {
            var swaps = ["right": right, "left": left]
            let notes = pattern.prompts.compactMap { cue -> Hit? in
                guard swaps[cue.zone, default: 0] > 0 else { return cue }
                swaps[cue.zone, default: 0] -= 1
                return missing ? nil : Hit(cue.time, cue.zone == "right" ? "left" : "right", 80)
            }
            return CheckReview(pattern: pattern, responses: notes, elapsed: pattern.duration)
        }
        XCTAssertNil(review(right: 0, left: 0).padToRelearn { _ in true })
        // Three of four is good enough.
        XCTAssertNil(review(right: 1, left: 1).padToRelearn { _ in true })
        XCTAssertEqual(review(right: 2, left: 1).padToRelearn { _ in true }, "right")
        XCTAssertEqual(review(right: 2, left: 4).padToRelearn { _ in true }, "left")
        XCTAssertEqual(review(right: 2, left: 4).padToRelearn { $0 != "left" }, "right")
        // Nothing was heard, so there is nothing to tell apart.
        XCTAssertNil(review(right: 4, left: 4, missing: true).padToRelearn { _ in true })
    }

    func testBoundaryStrikeStaysPendingUntilTheWholeWindowCloses() throws {
        let pattern = try pair()
        let first = pattern.prompts[0]
        let start = first.time - pattern.radius
        let end = first.time + pattern.radius
        let early = Hit(start, first.zone, 100)
        let pending = CheckReview(pattern: pattern, responses: [early], elapsed: first.time)
        XCTAssertEqual(pending.score.extras, 0)
        XCTAssertTrue(pending.rows.isEmpty)
        for boundary in [start, end] {
            let response = Hit(boundary, first.zone, 100)
            let closed = CheckReview(pattern: pattern, responses: [response], elapsed: end)
            XCTAssertEqual(closed.score.correct, 1)
            XCTAssertEqual(closed.score.extras, 0)
        }
    }

    func testAmbiguousChordDoesNotDependOnDeliveryOrder() throws {
        let pattern = try pair()
        let cue = pattern.prompts[0]
        let other = Hit(cue.time, "left", 80)
        let elapsed = cue.time + pattern.radius
        let review = CheckReview(pattern: pattern, responses: [cue, other], elapsed: elapsed)
        XCTAssertEqual(review, CheckReview(pattern: pattern, responses: [other, cue], elapsed: elapsed))
        XCTAssertEqual(review.score.hits, 1)
        XCTAssertEqual(review.score.extras, 1)
        XCTAssertEqual(review.rows.first?.wrong, 1)
        XCTAssertNil(review.rows.first?.mistakenFor)
        let duplicate = CheckReview(pattern: pattern, responses: [cue, cue], elapsed: elapsed)
        XCTAssertEqual(duplicate.rows.first?.correct, 1)
        XCTAssertEqual(duplicate.score.extras, 1)
    }

    func testRestCountsOnlyObservedTimeAndExcludesTheGapAfterTheLastTap() throws {
        let pattern = try pair()
        let start = try XCTUnwrap(pattern.restStart)
        let extras = [-0.2, 0, 0.4, 1.8, 2.2].map { Hit(start + $0, "right", 70) }
        func review(_ elapsed: Double) -> CheckReview {
            CheckReview(pattern: pattern, responses: pattern.prompts + extras, elapsed: elapsed)
        }
        let gap = review(start - 0.1)
        XCTAssertEqual(gap.score.correct, 8)
        XCTAssertEqual(gap.score.extras, 1)
        XCTAssertEqual(gap.restDuration, 0)
        XCTAssertEqual(gap.restHits, 0)
        XCTAssertFalse(gap.finished)
        let partial = review(start + 1)
        XCTAssertEqual(partial.restDuration, 1, accuracy: 1e-10)
        XCTAssertEqual(partial.restHits, 2)
        XCTAssertEqual(partial.score.extras, 3)
        XCTAssertFalse(partial.finished)
        let final = review(pattern.duration)
        XCTAssertTrue(final.finished)
        XCTAssertEqual(final.restDuration, 2, accuracy: 1e-10)
        XCTAssertEqual(final.restHits, 3)
        XCTAssertEqual(final.score.extras, 4)
        XCTAssertEqual(final, review(pattern.duration + 1))
    }

    func testRowsReconcileWithExistingScoreAtEachCutAndPreserveItsSchema() throws {
        let quick = GuidedPattern(playtest: .starter, quick: true)
        let recording = GuidedPattern(playtest: .starter, quick: false)
        let legacy = GuidedPattern(.starter)
        XCTAssertNil(quick.restStart)
        XCTAssertNil(recording.restStart)
        XCTAssertNil(legacy.restStart)
        XCTAssertEqual(recording.duration, try XCTUnwrap(recording.freePlayStart) + 30)
        for plan in [quick, recording, legacy, try pair()] {
            let notes =
                plan.prompts.enumerated().compactMap { i, cue in
                    i.isMultiple(of: 3) ? nil : Hit(cue.time, i.isMultiple(of: 2) ? "other" : cue.zone, 90)
                } + [Hit(plan.duration - 0.1, "late", 90)]
            for t in plan.prompts.map(\.time) + [plan.duration] {
                let review = CheckReview(pattern: plan, responses: notes, elapsed: t)
                let score = PromptScore(pattern: plan, responses: notes, elapsed: t)
                XCTAssertEqual(review.score, score)
                XCTAssertEqual(review.rows.reduce(0) { $0 + $1.prompts }, score.prompts)
                XCTAssertEqual(review.rows.reduce(0) { $0 + $1.correct }, score.correct)
                XCTAssertEqual(review.rows.reduce(0) { $0 + $1.missed }, score.prompts - score.hits)
                XCTAssertEqual(review.rows.reduce(0) { $0 + $1.wrong }, score.hits - score.correct)
            }
        }
        let saved = CheckReview(
            pattern: recording, responses: [Hit(recording.duration - 1, "late", 80)],
            elapsed: recording.duration)
        XCTAssertEqual(saved.score.extras, 0)
        XCTAssertEqual(saved.restHits, 0)
        XCTAssertEqual(saved.restDuration, 0)
        let encoded = try JSONEncoder().encode(saved.score)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Int])
        XCTAssertEqual(Set(fields.keys), ["prompts", "hits", "correct", "extras"])
    }
}
