import AudioToolbox
import XCTest

@testable import CouchDrumsCore

final class MIDIClipTests: XCTestCase {
    // Read the exported bytes without using any of the writer's types or helpers.
    // Rows are [absolute tick, note, velocity], where zero denotes a release.
    private func parse(_ data: Data, tempo: Int = 500_000, end: Int? = nil) throws -> [[Int]] {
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
                if let end { XCTAssertEqual(tick, end) }
                else { XCTAssertEqual(gap, 0) }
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

    func testLoopEndsOnBeatFourEvenWithASilentTail() throws {
        let clip = try XCTUnwrap(MIDIClip(loopAt: 120, rate: 48000, hits: [(0, 38, 90)]))
        let data = try clip.data()
        XCTAssertEqual(try parse(data, end: 3840), [[0, 38, 90], [115, 38, 0]])
        var sequence: MusicSequence?
        XCTAssertEqual(NewMusicSequence(&sequence), noErr)
        let song = try XCTUnwrap(sequence)
        defer { DisposeMusicSequence(song) }
        XCTAssertEqual(MusicSequenceFileLoadData(song, data as CFData, .midiType, []), noErr)
        var output: MusicTrack?
        XCTAssertEqual(MusicSequenceGetIndTrack(song, 0, &output), noErr)
        let track = try XCTUnwrap(output)
        var length: MusicTimeStamp = 0
        var size = UInt32(MemoryLayout.size(ofValue: length))
        XCTAssertEqual(MusicTrackGetProperty(track, kSequenceTrackProperty_TrackLength, &length, &size), noErr)
        XCTAssertEqual(length, 4, accuracy: 0.0001)
    }

    func testFractionalBarKeepsTheLastSampleAndReleasesByTheBarLine() throws {
        var clip = try XCTUnwrap(MIDIClip(loopAt: 137, rate: 44100,
            hits: [(0, 42, 41), (0, 38, 127), (211, 38, 82), (77254, 42, 68), (77255, 42, 23)]))
        XCTAssertFalse(clip.append(note: 36, velocity: 80, time: 1))
        XCTAssertEqual(try parse(clip.data(), tempo: 437956, end: 3840), [
            [0, 42, 41], [0, 38, 127], [9, 38, 0], [10, 38, 82],
            [132, 42, 0], [142, 38, 0], [3839, 42, 68], [3839, 42, 0],
            [3839, 42, 23], [3840, 42, 0],
        ])
        XCTAssertNil(MIDIClip(loopAt: 137, rate: 44100, hits: [(0, 42, 62), (77256, 42, 95)]))
        XCTAssertNil(MIDIClip(loopAt: 120, rate: 48000, hits: [(0, 42, 62), (96000, 42, 95)]))
        XCTAssertNil(MIDIClip(loopAt: 120, rate: .nan, hits: [(0, 42, 62)]))
        XCTAssertNil(MIDIClip(loopAt: 120, rate: 48000, hits: [(1, 42, 62)]))
    }

    func testExportUsesCapturedFramesAndArmedMappingAcrossDifferentBuffers() throws {
        for q in [32, 64] {
            let audio = DrumAudio()
            var kit = Setup.tablePair
            kit.sounds[kit.activeSound].channels[kit.zones[0].id] = Mix(.floorTom)
            XCTAssertTrue(audio.configure(kit))
            XCTAssertTrue(audio.armLoop(bpm: 120))
            XCTAssertNil(audio.loopClip())
            let pcm = [Float](repeating: 0, count: q)
            var left = pcm, right = pcm
            pcm.withUnsafeBufferPointer { buffer in
                for i in stride(from: 0, to: 100000, by: q) {
                    if i == 0 {
                        XCTAssertTrue(audio.play(0, velocity: 89, time: 0.003))
                        XCTAssertTrue(audio.play(1, velocity: 111, time: 0.001))
                    }
                    if i == 24000 { XCTAssertTrue(audio.play(0, velocity: 47, time: 2.9)) }
                    if i == 96000 { XCTAssertTrue(audio.play(1, velocity: 109, time: 1.9)) }
                    audio.simulate(buffer, at: Double(i) / 48000, scene: nil, left: &left, right: &right)
                    if i + q == 96000 - q { XCTAssertNil(audio.loopClip()) }
                }
            }
            // An instrument edit after the bar cannot rewrite the armed map.
            kit.sounds[kit.activeSound].channels[kit.zones[0].id] = Mix(.ride)
            XCTAssertTrue(audio.configure(kit))
            let captured = try XCTUnwrap(audio.loopClip())
            XCTAssertEqual(captured.count, 3)
            let tom = Int(Instrument.floorTom.note), snare = Int(Instrument.snare.note)
            XCTAssertEqual(try parse(captured.data(), end: 3840), [
                [0, tom, 89], [0, snare, 111], [115, tom, 0], [115, snare, 0],
                [960, tom, 47], [1075, tom, 0],
            ])
            XCTAssertEqual(try captured.data(), try audio.loopClip()?.data())
            XCTAssertTrue(audio.clearLoop())
            XCTAssertEqual(audio.padLoop, .idle)
            XCTAssertNil(audio.loopClip())
            XCTAssertTrue(audio.armLoop(bpm: 90))
            XCTAssertEqual(audio.padLoop, .armed)
            XCTAssertEqual(audio.loopProgress, 0)
            XCTAssertNil(audio.loopClip())
        }
    }

    func testFailedLoopWriteKeepsTheExactBarForRetry() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let blocked = dir.appending(path: "blocked")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        try Data().write(to: blocked)
        let bar = try XCTUnwrap(MIDIClip(loopAt: 90, rate: 48000, hits: [(0, 42, 77), (24000, 38, 85)]))
        var take = PadTake()
        XCTAssertThrowsError(try take.saveLoop(bar, in: blocked))
        XCTAssertEqual(take.status, .retry(2))
        take.begin(bpm: 240)
        take.record(note: 36, velocity: 100, time: 3)
        try take.finish(in: dir)
        guard case .saved(2, let url) = take.status else { return XCTFail("Lost retry") }
        XCTAssertTrue(url.lastPathComponent.hasPrefix("Loop-"))
        XCTAssertEqual(try Data(contentsOf: url), try bar.data())
        try take.saveLoop(bar, in: dir)
        XCTAssertEqual(take.status, .saved(2, url))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)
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
