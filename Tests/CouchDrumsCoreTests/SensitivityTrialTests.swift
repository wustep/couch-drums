import XCTest

@testable import CouchDrumsCore

final class SensitivityTrialTests: XCTestCase {
    private let setup = Setup.starter
    private var pair: GuidedPattern {
        GuidedPattern(alternating: setup.zones[0], and: setup.zones[1])!
    }

    private func check(
        skipping: Set<Int> = [], wrong: Set<Int> = [], extra: [Double] = [], end: Double? = nil
    ) -> CheckReview {
        let pattern = pair
        var notes = [Hit]()
        for (i, cue) in pattern.prompts.enumerated() where !skipping.contains(i) {
            let zone = wrong.contains(i) ? setup.zones[2].id : cue.zone
            notes.append(Hit(cue.time, zone, 80))
        }
        notes += extra.map { Hit($0, setup.zones[0].id, 60) }
        return CheckReview(pattern: pattern, responses: notes, elapsed: end ?? pattern.duration)
    }

    func testMoreSensitivityRequiresMissesWithoutExtraNotes() throws {
        let baseline = check(skipping: [0, 2, 4])
        let trial = try XCTUnwrap(SensitivityTrial(report: baseline, setup: setup))
        XCTAssertEqual(trial.direction, .more)
        XCTAssertEqual(trial.threshold, 0.009)
        XCTAssertEqual(setup.threshold, trial.original)
        XCTAssertTrue(trial.improved(check(skipping: [0])))
        XCTAssertFalse(trial.improved(baseline))
        XCTAssertFalse(trial.improved(check(end: pair.duration - 0.001)))
        XCTAssertFalse(trial.improved(check(extra: [0.5])))
        XCTAssertFalse(trial.improved(check(wrong: [2])))
        // A better overall count cannot hide a new miss on the other pad.
        XCTAssertFalse(trial.improved(check(skipping: [1])))
    }

    func testFewerExtrasMustPreserveEveryPadAndTheRest() throws {
        let trial = try XCTUnwrap(SensitivityTrial(report: check(extra: [8.4]), setup: setup))
        XCTAssertEqual(trial.direction, .less)
        XCTAssertEqual(trial.threshold, 0.036)
        XCTAssertTrue(trial.improved(check()))
        XCTAssertFalse(trial.improved(check(wrong: [0])))
        XCTAssertFalse(trial.improved(check(skipping: [0])))
        let early = try XCTUnwrap(SensitivityTrial(report: check(extra: [0.2, 0.5]), setup: setup))
        XCTAssertFalse(early.improved(check(extra: [8.8])))
        XCTAssertTrue(early.improved(check(extra: [0.1])))
    }

    func testNoOfferForAmbiguousOrIncompleteChecksOrCameraOnlyPads() {
        for review in [
            check(), check(skipping: [0]), check(skipping: Set(0..<8)), check(wrong: [0, 1]),
            check(skipping: [1, 2], extra: [0.3]), check(extra: [0.3]),
            check(skipping: [1, 2], end: 8.6), check(wrong: [0], extra: [0.3, 0.5]),
        ] {
            XCTAssertNil(SensitivityTrial(report: review, setup: setup))
        }
        let candidate = check(skipping: [1, 2])
        var mixed = setup
        mixed.zones[2].cameraOnly = true
        XCTAssertNil(SensitivityTrial(report: candidate, setup: mixed))
        mixed = setup
        mixed.trigger = .camera
        XCTAssertNil(SensitivityTrial(report: candidate, setup: mixed))
        mixed = setup
        mixed.zones.removeFirst()
        XCTAssertNil(SensitivityTrial(report: candidate, setup: mixed))
    }

    func testOnlyTheSameExerciseCanQualify() throws {
        let trial = try XCTUnwrap(SensitivityTrial(report: check(skipping: [0, 1]), setup: setup))
        let other = try XCTUnwrap(GuidedPattern(alternating: setup.zones[1], and: setup.zones[0]))
        XCTAssertFalse(trial.improved(CheckReview(pattern: other, responses: other.prompts, elapsed: other.duration)))
        let quick = GuidedPattern(playtest: setup, quick: true)
        let baseline = CheckReview(pattern: quick, responses: Array(quick.prompts.dropLast(2)), elapsed: quick.duration)
        let next = try XCTUnwrap(SensitivityTrial(report: baseline, setup: setup))
        XCTAssertTrue(next.improved(CheckReview(pattern: quick, responses: quick.prompts, elapsed: quick.duration)))
    }

    func testTrialStaysInsideTheAvailableControls() {
        let more = SensitivityTrial.Direction.more, less = SensitivityTrial.Direction.less
        XCTAssertEqual(more.threshold(from: 0.0015), 0.001)
        XCTAssertEqual(less.threshold(from: 0.18), 0.2)
        XCTAssertNil(more.threshold(from: 0.001))
        XCTAssertNil(less.threshold(from: 0.2))
        XCTAssertNil(less.threshold(from: 0.0001))
        XCTAssertNil(more.threshold(from: .nan))
    }
}
