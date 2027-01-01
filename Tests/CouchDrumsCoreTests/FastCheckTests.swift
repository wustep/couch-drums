import XCTest

@testable import CouchDrumsCore

final class FastCheckTests: XCTestCase {
    /// Play one phrase from `start` and let it end. Returns the time after the quiet.
    @discardableResult
    private func play(_ zones: [String], gap: Double = 0.1, from start: Double, in check: inout FastCheck) -> Double {
        for (i, zone) in zones.enumerated() {
            check.observe(zone, at: start + Double(i) * gap)
            check.advance(to: start + Double(i) * gap + 0.01)
        }
        let end = start + Double(zones.count - 1) * gap + FastCheck.quiet
        check.advance(to: end + 0.001)
        return end + 0.1
    }
    private let turns = ["a", "b", "a", "b", "a", "b", "a", "b"]
    private let doubles = ["a", "a", "b", "b", "a", "a", "b", "b"]

    func testScoresEachPhraseByOrder() throws {
        var check = try XCTUnwrap(FastCheck("a", "b"))
        XCTAssertNil(FastCheck("a", "a"))
        // The third note goes to the other pad and the last to a third one.
        let next = play(["a", "b", "b", "b", "a", "b", "a", "kick"], from: 5, in: &check)
        XCTAssertEqual(check.current, 1)
        XCTAssertEqual(check.right(in: 0), 6)
        XCTAssertEqual((0..<8).map { check.isRight($0, in: 0) }, [true, true, false, true, true, true, true, false])
        play(doubles, gap: 0.12, from: next, in: &check)
        XCTAssertTrue(check.finished)
        XCTAssertEqual(check.right, 14)
        XCTAssertEqual(check.total, 16)
        XCTAssertEqual(try XCTUnwrap(check.gap), 0.11, accuracy: 0.011)
        XCTAssertTrue(check.wasFast)
        let done = check
        check.observe("a", at: 60)
        check.advance(to: 90)
        XCTAssertEqual(check, done, "Playing on after the end changes nothing")
    }

    /// One missed tap would turn a perfect alternation into seven wrong pads.
    func testNeverScoresPadsWhenTheCountIsWrong() throws {
        var check = try XCTUnwrap(FastCheck("a", "b"))
        var next = play(Array(turns.dropFirst()), from: 1, in: &check)
        XCTAssertEqual(check.current, 0, "One more attempt")
        XCTAssertEqual(check.phrases[0].miscount, 7)
        XCTAssertTrue(check.phrases[0].notes.isEmpty)
        next = play(turns + ["b"], from: next, in: &check)
        XCTAssertEqual(check.current, 1)
        XCTAssertNil(check.right(in: 0))
        XCTAssertNil(check.isRight(0, in: 0))
        play(doubles, from: next, in: &check)
        XCTAssertEqual(check.right, 8)
        XCTAssertEqual(check.total, 8, "The uncounted phrase is left out of the total")
    }

    func testASecondAttemptReplacesTheFirst() throws {
        var check = try XCTUnwrap(FastCheck("a", "b"))
        let next = play(["a", "b", "a"], from: 1, in: &check)
        play(turns, from: next, in: &check)
        XCTAssertEqual(check.current, 1)
        XCTAssertEqual(check.right(in: 0), 8)
    }

    func testWaitsForQuietAndIgnoresBadTimes() throws {
        var check = try XCTUnwrap(FastCheck("a", "b"))
        check.advance(to: 100)
        XCTAssertEqual(check.current, 0, "Waiting for the first tap has no deadline")
        check.observe("a", at: 10)
        check.observe("b", at: 9)
        check.observe("b", at: .nan)
        check.advance(to: 10 + FastCheck.quiet - 0.01)
        XCTAssertEqual(check.phrases[0].notes.map(\.zone), ["a"])
        XCTAssertNil(check.phrases[0].miscount)
    }

    func testReportsSlowPlay() throws {
        var check = try XCTUnwrap(FastCheck("a", "b"))
        let next = play(turns, gap: 0.5, from: 1, in: &check)
        play(doubles, gap: 0.5, from: next, in: &check)
        XCTAssertEqual(check.right, 16)
        XCTAssertFalse(check.wasFast)
        XCTAssertNil(FastCheck("a", "b")?.gap)
    }
}
