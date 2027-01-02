import XCTest
@testable import CouchDrumsCore

final class PhraseRecordingTests: XCTestCase {
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url.appending(path: "Take.drumsession", directoryHint: .isDirectory)
    }

    func testGuideTapsComeFirstAndOnlyUseThePair() throws {
        let setup = Setup.couch
        let pattern = try XCTUnwrap(GuidedPattern(phrases: setup.zones[3], and: setup.zones[1], in: setup))
        XCTAssertEqual(pattern.prompts.count, 12)
        XCTAssertEqual(Set(pattern.prompts.map(\.zone)), [setup.zones[3].id, setup.zones[1].id])
        XCTAssertGreaterThan(try XCTUnwrap(pattern.freePlayStart), pattern.prompts.last!.time)
        XCTAssertNil(pattern.restStart)
        XCTAssertNil(GuidedPattern(phrases: setup.zones[0], and: setup.zones[0], in: setup))
    }

    func testARepeatedPhraseIsTheOnlyOneLabelled() throws {
        for quantum in [32, 64] {
            let url = folder()
            let taps = try Synthetic.recordPhrases(at: url, quantum: quantum, retry: true)
            let session = try Session.read(url)
            let phrases = try XCTUnwrap(session.playtest?.phrases)
            XCTAssertEqual(session.source, "phrases")
            XCTAssertEqual(session.labels.map(\.zone), taps.prefix(12).map(\.zone))
            // Twelve guide taps, seven from the short attempt, then sixteen.
            XCTAssertEqual(taps.count, 35)
            XCTAssertEqual(phrases.map(\.notes.count), [8, 8])
            for (tap, note) in zip(taps.suffix(16), phrases.flatMap(\.notes)) {
                XCTAssertEqual(tap.zone, note.zone)
                XCTAssertEqual(tap.time, note.time, accuracy: 0.005)
            }
            XCTAssertEqual(phrases.map(\.right), [8, 8])

            // The short attempt is kept too, with the taps it asked for.
            let attempts = try XCTUnwrap(session.playtest?.attempts)
            XCTAssertEqual(attempts.map(\.heard), [7, 8, 8])
            XCTAssertEqual(attempts[0].pads, attempts[1].pads)
            XCTAssertEqual(attempts[1].pads, phrases[0].notes.map(\.zone))
            XCTAssertEqual(attempts[2].pads, phrases[1].notes.map(\.zone))
            XCTAssertEqual(attempts[0].start, session.playtest?.freePlayStart)
            for (attempt, count) in zip(attempts, [7, 8, 8]) {
                XCTAssertEqual(taps.count { attempt.start < $0.time && $0.time < attempt.end }, count)
            }
            XCTAssertEqual(attempts.dropFirst().map(\.start), attempts.dropLast().map(\.end))
        }
    }

    func testLabelsFollowTheOrderAndNotThePlayedPad() throws {
        var check = try XCTUnwrap(FastCheck("a", "b"))
        for i in 0..<8 { check.observe("a", at: 100 + Double(i) * 0.1) }
        // Eight notes could still become nine until the phrase has ended.
        XCTAssertTrue(check.recorded(from: 90).isEmpty)
        check.advance(to: 102)
        let phrase = try XCTUnwrap(check.recorded(from: 90).first)
        XCTAssertEqual(phrase.notes.map(\.zone), ["a", "b", "a", "b", "a", "b", "a", "b"])
        XCTAssertEqual(phrase.played, Array(repeating: "a", count: 8))
        XCTAssertEqual(phrase.right, 4)
        XCTAssertEqual(phrase.notes[0].time, 10, accuracy: 1e-9)
        for _ in 0..<2 {
            for i in 0..<7 { check.observe("b", at: 103 + Double(i) * 0.1) }
            check.advance(to: 105)
        }
        XCTAssertTrue(check.finished)
        XCTAssertEqual(check.recorded(from: 90).count, 1)
    }

    func testAnUnfinishedAttemptEndsWithTheTake() throws {
        var check = try XCTUnwrap(FastCheck("a", "b"))
        XCTAssertEqual(check.recordedAttempts(from: 90, playing: 15, until: 20).map(\.heard), [0])
        for i in 0..<5 { check.observe("a", at: 106 + Double(i) * 0.1) }
        check.advance(to: 107.5)
        check.observe("a", at: 109)
        let attempts = check.recordedAttempts(from: 90, playing: 15, until: 19.5)
        XCTAssertEqual(attempts.map(\.heard), [5, 1])
        XCTAssertEqual(attempts.map(\.start), [15, 17.5])
        XCTAssertEqual(attempts.map(\.end), [17.5, 19.5])
    }

    func testLostEventsRemoveEveryLabel() throws {
        let setup = Setup.tablePair
        for (missed, count) in [(0, 1), (1, 0)] {
            let url = folder()
            let take = try SessionRecorder(at: url, setup: setup, rate: 48000, start: 10,
                                           exercise: .phrases(first: setup.zones[0].id, second: setup.zones[1].id))
            try take.append(GrayFrame(width: 4, height: 4, pixels: Array(0..<16), time: 10.1))
            [Float](repeating: 0, count: 48000 * 16).withUnsafeBufferPointer { take.append(time: 10, pcm: $0) }
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "Unfinished takes stay out of Documents")
            var check = try XCTUnwrap(FastCheck(setup.zones[0].id, setup.zones[1].id))
            for i in 0..<8 { check.observe(setup.zones[0].id, at: 24 + Double(i) * 0.1) }
            check.advance(to: 26)
            let saved = try take.finish(missedQueueWrites: missed, fast: check)
            XCTAssertEqual(saved.playtest?.phrases?.count, count)
            XCTAssertEqual(try Session.read(url).playtest?.phrases, saved.playtest?.phrases)
        }
    }

    func testOlderTakesHaveNoPhrasesAndBadLabelsAreRejected() throws {
        let url = folder()
        _ = try Synthetic.recordPair(at: url, quantum: 64)
        let text = try String(contentsOf: url.appending(path: "session.json"), encoding: .utf8)
        XCTAssertFalse(text.contains("phrases"))
        var session = try Session.read(url)
        XCTAssertNil(session.playtest?.phrases)
        let pad = session.setup.zones[0].id
        for (note, played) in [(Hit(1, "missing", 0), [pad]), (Hit(-1, pad, 0), [pad]), (Hit(1, pad, 0), [])] {
            session.playtest?.phrases = [RecordedPhrase(notes: [note], played: played)]
            try session.save(at: url)
            XCTAssertThrowsError(try Session.read(url))
        }
        session.playtest?.phrases = nil
        for (pads, start, end) in [(["missing"], 1.0, 2.0), ([pad], -1, 2), ([pad], 2, 1)] {
            session.playtest?.attempts = [RecordedAttempt(pads: pads, start: start, end: end, heard: 7)]
            try session.save(at: url)
            XCTAssertThrowsError(try Session.read(url))
        }
    }
}
