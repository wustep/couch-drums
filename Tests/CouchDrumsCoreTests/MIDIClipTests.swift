import AudioToolbox
import XCTest

@testable import CouchDrumsCore

final class MIDIClipTests: XCTestCase {
    // Read the exported bytes without using any of the writer's types or helpers.
    // Rows are [absolute tick, note, velocity], where zero denotes a release.
    private func parse(_ data: Data, tempo: Int = 500_000) throws -> [[Int]] {
        var bytes = data.makeIterator()
        func byte() throws -> Int { Int(try XCTUnwrap(bytes.next())) }
        func number(_ width: Int) throws -> Int {
            var value = 0
            for _ in 0..<width { value = try value * 256 + byte() }
            return value
        }
        func delta() throws -> Int {
            var value = 0
            for i in 0..<4 {
                let b = try byte()
                if i == 0 { XCTAssertNotEqual(b, 0x80, "Non-minimal delta") }
                value = value * 128 + b % 128
                if b < 128 { return value }
            }
            throw CocoaError(.fileReadCorruptFile)
        }
        XCTAssertEqual(try number(4), 0x4D54_6864)  // MThd
        XCTAssertEqual(try number(4), 6)
        XCTAssertEqual(try number(2), 0)
        XCTAssertEqual(try number(2), 1)
        XCTAssertEqual(try number(2), 960)
        XCTAssertEqual(try number(4), 0x4D54_726B)  // MTrk
        XCTAssertEqual(try number(4), data.count - 22)
        XCTAssertEqual(try delta(), 0)
        XCTAssertEqual(try number(3), 0xFF_51_03)
        XCTAssertEqual(try number(3), tempo)
        var active = Set<Int>()
        var rows: [[Int]] = []
        var tick = 0
        while true {
            let gap = try delta()
            tick += gap
            let status = try byte()
            if status == 0xFF {
                XCTAssertEqual(gap, 0)
                XCTAssertEqual(try number(2), 0x2F00)
                XCTAssertNil(bytes.next())
                XCTAssertTrue(active.isEmpty)
                return rows
            }
            let note = try byte()
            let velocity = try byte()
            XCTAssertLessThan(note, 128)
            if status == 0x99 {
                XCTAssertTrue((1...127).contains(velocity))
                XCTAssertTrue(active.insert(note).inserted, "Unreleased retrigger")
            } else {
                XCTAssertEqual(status, 0x89)
                XCTAssertEqual(velocity, 0)
                XCTAssertNotNil(active.remove(note))
            }
            rows.append([tick, note, velocity])
        }
    }

    func testRejectsInvalidHitsAndUnencodableSpans() {
        var clip = MIDIClip(bpm: 120)
        for t in [Double.nan, .infinity, -.infinity] {
            XCTAssertFalse(clip.append(note: 38, velocity: 90, time: t))
        }
        for velocity in [Int.min, 0, 128, Int.max] {
            XCTAssertFalse(clip.append(note: 38, velocity: velocity, time: 1))
        }
        XCTAssertFalse(clip.append(note: 128, velocity: 90, time: 1))
        XCTAssertEqual(clip.count, 0)
        XCTAssertThrowsError(try clip.data())
        clip.append(note: 38, velocity: 1, time: 0)
        clip.append(note: 38, velocity: 127, time: .greatestFiniteMagnitude)
        XCTAssertThrowsError(try clip.data())
    }

    func testTempoBoundsAndFirstStrikeStartsAtZero() throws {
        for (bpm, tempo, gate) in [(Int.min, 2_000_000, 29), (137, 437_956, 132), (Int.max, 200_000, 288)] {
            var clip = MIDIClip(bpm: bpm)
            XCTAssertTrue(clip.append(note: 38, velocity: 127, time: 87654.125))
            XCTAssertEqual(try parse(clip.data(), tempo: tempo), [[0, 38, 127], [gate, 38, 0]])
        }
    }

    func testLateArrivalAndStableChordOrder() throws {
        var clip = MIDIClip(bpm: 120)
        clip.append(note: 42, velocity: 1, time: 80.125)
        clip.append(note: 38, velocity: 97, time: 80.125)
        clip.append(note: 36, velocity: 64, time: 80)
        XCTAssertEqual(clip.count, 3)
        let data = try clip.data()
        XCTAssertEqual(try clip.data(), data)
        XCTAssertEqual(
            try parse(data),
            [[0, 36, 64], [115, 36, 0], [240, 42, 1], [240, 38, 97], [355, 42, 0], [355, 38, 0]])
    }

    func testSameTickAndOneTickRetriggersReleaseBeforeFollowingAttack() throws {
        var clip = MIDIClip(bpm: 120)
        clip.append(note: 38, velocity: 50, time: 10)
        clip.append(note: 38, velocity: 60, time: 10)
        clip.append(note: 38, velocity: 70, time: 10.0006)
        clip.append(note: 38, velocity: 80, time: 10.010)
        XCTAssertEqual(
            try parse(clip.data()),
            [
                [0, 38, 50], [0, 38, 0], [0, 38, 60], [1, 38, 0],
                [1, 38, 70], [18, 38, 0], [19, 38, 80], [134, 38, 0],
            ])
    }

    func testEveryDeltaWidthAndFirstUnrepresentableGap() throws {
        for gap in [127, 128, 16_383, 16_384, 2_097_151, 2_097_152, 268_435_455, 268_435_456] {
            var clip = MIDIClip(bpm: 120)
            let tick = 115 + gap
            clip.append(note: 36, velocity: 80, time: 0)
            clip.append(note: 36, velocity: 80, time: Double(tick) / 1920)
            if gap > 268_435_455 {
                XCTAssertThrowsError(try clip.data())
            } else {
                XCTAssertEqual(try parse(clip.data())[2], [tick, 36, 80])
            }
        }
    }

    func testAudioToolboxCanReadTheFileInMemory() throws {
        var clip = MIDIClip(bpm: 110)
        clip.append(note: 38, velocity: 88, time: 1)
        var sequence: MusicSequence?
        XCTAssertEqual(NewMusicSequence(&sequence), noErr)
        let track = try XCTUnwrap(sequence)
        defer { DisposeMusicSequence(track) }
        let data = try clip.data()
        XCTAssertEqual(MusicSequenceFileLoadData(track, data as CFData, .midiType, []), noErr)
        var count: UInt32 = 0
        XCTAssertEqual(MusicSequenceGetTrackCount(track, &count), noErr)
        XCTAssertEqual(count, 1)
    }
}
