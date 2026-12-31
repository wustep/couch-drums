import XCTest
@testable import CouchDrumsCore

final class PadTakeTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    func testArmAndFinishWithNoHitsLeavesNoFileOrFolder() throws {
        var take = PadTake()
        take.record(note: 38, velocity: 92, time: 10)
        XCTAssertEqual(take.status, .idle)
        take.begin(bpm: 112)
        take.record(note: 38, velocity: 0, time: 12)
        XCTAssertEqual(take.status, .recording(0))
        try take.finish(in: folder)
        XCTAssertEqual(take.status, .idle)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testFinalHitAndChordSavedExactlyOnceWithNoHistoryLimit() throws {
        var take = PadTake()
        var reference = MIDIClip(bpm: 171)
        take.begin(bpm: 171)
        for i in 0..<41 {
            let time = 4000 + Double(i / 2) * 0.097
            let note = i.isMultiple(of: 2) ? Instrument.snare.note : Instrument.rightKick.note
            take.record(note: note, velocity: i + 20, time: time)
            reference.append(note: note, velocity: i + 20, time: time)
        }
        XCTAssertEqual(take.status, .recording(41))
        try take.finish(in: folder)
        guard case .saved(41, let url) = take.status else { return XCTFail("Missing MIDI file") }
        XCTAssertEqual(url.pathExtension, "mid")
        XCTAssertEqual(try Data(contentsOf: url), try reference.data())
        try take.finish(in: folder)
        take.dismiss()
        XCTAssertEqual(take.status, .idle)
        take.begin(bpm: 90)
        take.record(note: 38, velocity: 100, time: 5000)
        try take.finish(in: folder)
        guard case .saved(1, let other) = take.status else { return XCTFail("Missing second file") }
        XCTAssertNotEqual(url, other)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 2)
    }

    func testUnwritableDestinationRetainsAndFreezesTheTakeForRetry() throws {
        var take = PadTake()
        take.begin(bpm: 90)
        take.record(note: 51, velocity: 96, time: 100)
        try Data([42]).write(to: folder)
        XCTAssertThrowsError(try take.finish(in: folder))
        XCTAssertEqual(take.status, .retry(1))
        take.dismiss()
        take.begin(bpm: 111)
        take.record(note: 38, velocity: 64, time: 101)
        XCTAssertEqual(take.status, .retry(1))
        XCTAssertEqual(try Data(contentsOf: folder), Data([42]))
        try FileManager.default.removeItem(at: folder)
        try take.finish(in: folder)
        guard case .saved(1, let url) = take.status else { return XCTFail("Retry failed") }
        var expected = MIDIClip(bpm: 90)
        expected.append(note: 51, velocity: 96, time: 100)
        XCTAssertEqual(try Data(contentsOf: url), try expected.data())
    }

    func testBoundedTakeStartsClockOnFirstHit() {
        var take = PadTake()
        take.begin(bpm: 300)
        XCTAssertFalse(take.atLimit(time: 99_000))
        take.record(note: 38, velocity: 50, time: 99_000)
        XCTAssertFalse(take.atLimit(time: 99_000 + PadTake.maxSpan - 1))
        XCTAssertTrue(take.atLimit(time: 99_000 + PadTake.maxSpan))
        for i in 1...PadTake.maxHits {
            take.record(note: 38, velocity: 50, time: 99_000 + Double(i) * 0.1)
        }
        XCTAssertTrue(take.atLimit(time: 104_000))
        XCTAssertEqual(take.status, .recording(PadTake.maxHits))
    }
}
