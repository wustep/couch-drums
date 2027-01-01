import XCTest
@testable import CouchDrumsCore

final class LiveMIDITests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    private func event(_ zone: Int, _ input: Double, velocity: Int = 83, loop: Bool = false) -> Played {
        Played(zone: zone, velocity: velocity, input: input, output: input + 0.15,
               inputBlock: input, accepted: input, scheduled: input, mic: true, peak: 0.5, looped: loop)
    }

    func testInputCutoffKeepsOutOfOrderChordAndRejectsManualDoubleCountAndLoop() throws {
        var take = PadTake()
        let audio = DrumAudio()
        var setup = Setup.tablePair
        setup.sounds[0].channels[setup.zones[0].id] = Mix(.floorTom)
        let other = setup.sound.mix(for: setup.zones[1]).instrument.note
        take.beginLive(setup: setup, bpm: 148, at: 100, mic: false, dropped: 7)
        setup.sounds[0].channels[setup.zones[0].id] = Mix(.snare)
        take.record(note: 30, velocity: 45, time: 100)
        take.record(event(0, 100.3, loop: true))
        take.record(event(1, 99.999))
        take.record(event(2, 100.2))
        take.record(event(0, 100.97, velocity: 99))
        take.requestFinish(at: 101)
        take.requestFinish(at: 102)
        take.record(event(1, 101))
        take.record(event(1, 101.1))
        take.cameraSubmitted(at: 100.99)
        XCTAssertFalse(take.readyToFinish(audio: audio, at: 101.02))
        take.cameraSubmitted(at: 101)
        XCTAssertTrue(take.readyToFinish(audio: audio, at: 101.04))
        take.record(event(0, 100))
        take.record(event(1, 100, velocity: 64))
        try take.finish(in: folder, dropped: 7)
        guard case .saved(3, let url) = take.status else { return XCTFail("Missing live chord") }
        var reference = MIDIClip(bpm: 148)
        reference.append(note: Instrument.floorTom.note, velocity: 83, time: 100)
        reference.append(note: other, velocity: 64, time: 100)
        reference.append(note: Instrument.floorTom.note, velocity: 99, time: 100.97)
        XCTAssertEqual(try Data(contentsOf: url), try reference.data())
        XCTAssertNil(take.issue)
        XCTAssertTrue(url.lastPathComponent.hasPrefix("Live-"))
        XCTAssertFalse(take.finishing)
        take.dismiss()
        XCTAssertFalse(take.isLive)
    }

    func testFinishKeepsLastMicChordThroughLookAheadAndUnpublishedSurface() throws {
        for q in [64, 32] {
            for surface in [false, true] {
                let audio = DrumAudio()
                var setup = Setup.tablePair
                setup.lookAhead = 0.15
                setup.bleedRejection = false
                XCTAssertTrue(audio.configure(setup))
                audio.focus([0, 1])
                audio.captureSurfaces(surface)
                var take = PadTake()
                take.beginLive(setup: setup, bpm: 125, at: 100, mic: true, dropped: audio.dropped)
                let end = 100 + 1.0 / 48000
                take.requestFinish(at: end)
                var left = [Float](repeating: 0, count: q), right = left
                var played = [Played]()
                var finished = false
                for i in stride(from: 0, to: 14_400, by: q) {
                    let t = 100 + Double(i) / 48000
                    var samples = [Float](repeating: 0, count: q)
                    if i == 0 || i == 3840 { samples[0] = 0.61 }
                    samples.withUnsafeBufferPointer {
                        audio.simulate($0, at: t, scene: Focus([0, 1]), left: &left, right: &right)
                    }
                    audio.processSurfaces(setup, now: t, learning: false) { _, _ in XCTFail() }
                    finished = take.readyToFinish(audio: audio, at: t + Double(q) / 48000)
                    while let e = audio.poll() {
                        played.append(e)
                        take.record(e)
                    }
                    if finished {
                        XCTAssertGreaterThan(t, 100.14)
                        XCTAssertLessThan(t, 100.16)
                        break
                    }
                }
                XCTAssertTrue(finished)
                XCTAssertEqual(played.map(\.zone), [0, 1])
                XCTAssertTrue(played.allSatisfy { $0.input < end && $0.output > end && $0.mic })
                try take.finish(in: folder, dropped: audio.dropped)
                guard case .saved(2, let url) = take.status else { return XCTFail("Missing delayed chord") }
                var reference = MIDIClip(bpm: 125)
                for e in played {
                    reference.append(note: setup.sound.mix(for: setup.zones[e.zone]).instrument.note,
                                     velocity: e.velocity, time: e.input)
                }
                XCTAssertEqual(try Data(contentsOf: url), try reference.data())
                XCTAssertNil(take.issue)
                audio.drain { _, _, _ in XCTFail("Unexpected recorded audio") }
            }
        }
    }

    func testHybridWaitsForBothSourcesAndIncludesLateCameraCommandExactlyOnce() throws {
        for q in [64, 32] {
            var setup = Setup.tablePair
            setup.zones[1].cameraOnly = true
            var take = PadTake()
            let audio = DrumAudio()
            XCTAssertTrue(audio.configure(setup))
            take.beginLive(setup: setup, bpm: 100, at: 10, mic: true, dropped: audio.dropped)
            take.requestFinish(at: 11)
            let zero = [Float](repeating: 0, count: q)
            var l = zero, r = zero
            func block(_ t: Double) {
                zero.withUnsafeBufferPointer { audio.simulate($0, at: t, scene: nil, left: &l, right: &r) }
            }
            block(11)
            XCTAssertFalse(take.readyToFinish(audio: audio, at: 11.01))
            XCTAssertTrue(audio.play(1, velocity: 91, time: 10.99))
            take.cameraSubmitted(at: 11.02)
            XCTAssertFalse(take.readyToFinish(audio: audio, at: 11.02))
            block(11.025)
            XCTAssertTrue(audio.play(1, time: 11.03))
            XCTAssertFalse(audio.recordingRoutesDrained)
            XCTAssertTrue(take.readyToFinish(audio: audio, at: 11.03))
            while let e = audio.poll() { take.record(e) }
            try take.finish(in: folder, dropped: audio.dropped)
            guard case .saved(1, _) = take.status else { return XCTFail("Lost a late camera strike") }
            XCTAssertNil(take.issue)
        }
    }

    func testTimeoutAndRetryFreezeAvailableNotesAndPartialName() throws {
        let audio = DrumAudio()
        var take = PadTake()
        take.beginLive(setup: .tablePair, bpm: 110, at: 1, mic: true, dropped: 0)
        take.record(event(0, 1.5))
        take.requestFinish(at: 2)
        XCTAssertFalse(take.readyToFinish(audio: audio, at: 2.499))
        XCTAssertTrue(take.readyToFinish(audio: audio, at: 2.5))
        try Data([1]).write(to: folder)
        XCTAssertThrowsError(try take.finish(in: folder, dropped: 0))
        XCTAssertEqual(take.status, .retry(1))
        XCTAssertFalse(take.finishing)
        take.beginLive(setup: .couch, bpm: 120, at: 3, mic: false, dropped: 2)
        take.record(event(0, 1.6))
        try FileManager.default.removeItem(at: folder)
        try take.finish(in: folder, dropped: 4)
        guard case .saved(1, let url) = take.status else { return XCTFail("Retry replaced notes") }
        XCTAssertTrue(url.lastPathComponent.hasPrefix("Live-partial-"))
        XCTAssertEqual(take.issue, .timeout)
        take.dismiss()
        take.begin(bpm: 99)
        take.record(note: 40, velocity: 80, time: 10)
        try take.finish(in: folder)
        guard case .saved(1, let pads) = take.status else { return XCTFail("Lost pad take") }
        XCTAssertTrue(pads.lastPathComponent.hasPrefix("Pads-"))
        XCTAssertNil(take.issue)
    }

    func testDroppedEventsInterruptionAndLimitAreNeverLabeledComplete() throws {
        for issue in [PadTake.Issue.interrupted, .queueLoss, .limit] {
            let audio = DrumAudio()
            var take = PadTake()
            take.beginLive(setup: .tablePair, bpm: 130, at: 30, mic: false, dropped: 1)
            take.record(event(1, 31))
            if issue == .limit {
                XCTAssertTrue(take.readyToFinish(audio: audio, at: 31 + PadTake.maxSpan))
            } else if issue == .queueLoss {
                take.requestFinish(at: 32)
                take.cameraSubmitted(at: 32)
                XCTAssertTrue(take.readyToFinish(audio: audio, at: 32))
            }
            try take.finish(in: folder, dropped: 2)
            guard case .saved(1, let url) = take.status else { return XCTFail("Missing partial take") }
            XCTAssertEqual(take.issue, issue)
            XCTAssertTrue(url.lastPathComponent.hasPrefix("Live-partial-"))
        }
    }
}
