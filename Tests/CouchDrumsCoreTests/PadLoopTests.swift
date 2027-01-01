import DrumDSP
import XCTest

@testable import CouchDrumsCore

final class PadLoopTests: XCTestCase {
    /// One nonzero sample per strike makes its exact render frame observable.
    private final class Rig {
        let dsp = cd_createEmpty()
        let rate: Double
        let sample: Int32
        var frame = 0
        var time: Double { 10 + Double(frame) / rate }
        var status: CDLoopStatus { cd_loopStatus(dsp) }

        init(rate: Double = 48_000) {
            self.rate = rate
            var impulse: [Float] = [0.125, 0]
            sample = cd_import(dsp, &impulse, 2, rate)
            cd_prepare(dsp, rate, rate)
        }
        deinit { cd_destroy(dsp) }

        func route(_ zone: Int32) -> CDRoute {
            CDRoute(zone: zone, sample: sample, level: 1, pan: -1, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
        }
        func hit(_ zone: Int32, velocity: Int32 = 127) {
            XCTAssertTrue(cd_play(dsp, route(zone), velocity, time))
        }
        @discardableResult func render(_ count: Int) -> [Float] {
            var left = [Float](repeating: 0, count: count)
            var right = left
            cd_output(dsp, &left, &right, Int32(count), time)
            frame += count
            return left
        }
        func events() -> [CDEvent] {
            var result: [CDEvent] = []
            var event = CDEvent()
            while cd_poll(dsp, &event) { result.append(event) }
            return result
        }
    }

    func testSnapshotIsFrozenUntilAnotherRequestSucceeds() {
        let rig = Rig(rate: 44100)
        var notes = [CDLoopNote](repeating: CDLoopNote(), count: Int(CDLoopCapacity))
        func copy(_ capacity: Int32 = Int32(CDLoopCapacity)) -> CDLoopInfo {
            cd_copyLoop(rig.dsp, &notes, capacity)
        }
        XCTAssertEqual(copy().count, 0)
        XCTAssertTrue(cd_armLoop(rig.dsp, 137))
        rig.hit(1, velocity: 89)
        rig.render(77255)
        XCTAssertEqual(copy().count, 0)
        rig.hit(7, velocity: 120)
        rig.render(1)
        XCTAssertEqual(copy(1).count, 0)
        let info = copy()
        XCTAssertEqual(info.count, 2)
        XCTAssertEqual(info.rate, 44100)
        XCTAssertEqual(info.bpm, 137)
        XCTAssertEqual(notes.prefix(2).map(\.offset), [0, 77255])
        XCTAssertEqual(notes.prefix(2).map(\.zone), [1, 7])
        XCTAssertEqual(notes.prefix(2).map(\.velocity), [89, 120])
        rig.hit(9)
        rig.render(77256)
        XCTAssertEqual(rig.events().filter(\.looped).map(\.zone), [1, 7, 1])
        XCTAssertEqual(copy().count, 2)
        for _ in 0..<256 { rig.hit(3) }
        XCTAssertFalse(cd_clearLoop(rig.dsp))
        XCTAssertFalse(cd_armLoop(rig.dsp, 80))
        XCTAssertTrue(rig.status.current)
        XCTAssertEqual(copy().count, 2)
        rig.render(32)
        XCTAssertTrue(cd_clearLoop(rig.dsp))
        XCTAssertEqual(copy().count, 0)
        XCTAssertTrue(cd_armLoop(rig.dsp, 240))
        XCTAssertFalse(rig.status.current)
        XCTAssertEqual(copy().count, 0)
        rig.hit(5)
        rig.render(44100)
        XCTAssertTrue(rig.status.current)
        XCTAssertEqual(copy().count, 1)
        XCTAssertEqual(notes[0].zone, 5)
        cd_prepare(rig.dsp, 48000, 48000)
        XCTAssertEqual(copy().count, 0)
    }

    func testSnapshotKeepsOnlyTheFirst128AcceptedPadsEvenIfFlashQueueFills() {
        let rig = Rig()
        XCTAssertTrue(cd_armLoop(rig.dsp, 240))
        for i in 0..<129 { rig.hit(Int32(i), velocity: Int32(i % 127 + 1)) }
        rig.render(96001)
        XCTAssertTrue(rig.status.full)
        XCTAssertGreaterThan(cd_dropped(rig.dsp), 0)
        var notes = [CDLoopNote](repeating: CDLoopNote(), count: 128)
        XCTAssertEqual(cd_copyLoop(rig.dsp, &notes, 128).count, 128)
        XCTAssertEqual(notes.map(\.zone), (0..<128).map(Int32.init))
        XCTAssertEqual(notes.map(\.velocity), (0..<128).map { Int32($0 % 127 + 1) })
    }

    func testFractionalBarRepeatsChordsAtAbsoluteSampleOffsetsWithoutDrift() {
        let rig = Rig(rate: 44_100)
        let offset = 211
        let bars = 8
        func start(_ bar: Int) -> Int { Int(ceil(Double(bar) * 240 * rig.rate / 137)) }

        XCTAssertTrue(cd_armLoop(rig.dsp, 137))
        rig.hit(3, velocity: 64)
        rig.hit(7)
        let chord = rig.render(offset)
        // A late-arriving timestamp still records at this render block's start.
        XCTAssertTrue(cd_play(rig.dsp, rig.route(9), 80, rig.time - 0.020))
        let single = rig.render(37)
        XCTAssertGreaterThan(chord[0], single[0])
        XCTAssertGreaterThan(single[0], 0)
        XCTAssertEqual(rig.status.phase, 2)
        XCTAssertEqual(rig.status.count, 3)
        XCTAssertTrue(rig.events().allSatisfy { !$0.looped })

        var expected: [Int: Float] = [:]
        for bar in 1...bars {
            expected[start(bar)] = chord[0]
            expected[start(bar) + offset] = single[0]
        }
        let end = start(bars) + offset + 32
        let sizes = [17, 256, 127, 1024, 511]
        var block = 0
        var actual: [Int: Float] = [:]
        while rig.frame < end {
            let base = rig.frame
            let pcm = rig.render(min(sizes[block % sizes.count], end - base))
            for i in pcm.indices where pcm[i] != 0 { actual[base + i] = pcm[i] }
            XCTAssertTrue((0...1).contains(rig.status.progress))
            block += 1
        }
        XCTAssertEqual(actual, expected)
        let events = rig.events()
        XCTAssertEqual(events.count, bars * 3)
        for (i, event) in events.enumerated() {
            let frame = start(1 + i / 3) + (i % 3 == 2 ? offset : 0)
            XCTAssertTrue(event.looped)
            XCTAssertFalse(event.mic)
            XCTAssertEqual(event.zone, [Int32(3), 7, 9][i % 3])
            XCTAssertEqual(event.velocity, [Int32(64), 127, 80][i % 3])
            XCTAssertEqual(event.output, 10 + Double(frame) / rig.rate, accuracy: 1e-10)
        }
        XCTAssertEqual(rig.status.phase, 3)
        XCTAssertEqual(rig.status.count, 3)
        XCTAssertFalse(rig.status.full)
    }

    func testArmingRespectsQueueOrderAndIgnoresInputAndImpactRoutes() {
        let rig = Rig()
        for bpm in [Int32.min, 0, 29, 301, Int32.max] { XCTAssertFalse(cd_armLoop(rig.dsp, bpm)) }
        rig.hit(1)
        XCTAssertTrue(cd_armLoop(rig.dsp, 240))
        XCTAssertEqual(rig.status.phase, 0)
        XCTAssertFalse(cd_play(rig.dsp, rig.route(2), 0, rig.time))
        XCTAssertTrue(cd_focus(rig.dsp, rig.route(3), rig.route(-1)))
        cd_settings(rig.dsp, 0.01, 0.004, 0, 0, true)
        var input = [Float](repeating: 0, count: 64)
        input[0] = 1
        cd_input(rig.dsp, &input, 64, rig.time - 0.002)
        rig.render(64)
        let before = rig.events()
        XCTAssertEqual(before.map(\.zone), [1, 3])
        XCTAssertEqual(before.map(\.mic), [false, true])
        XCTAssertEqual(rig.status.phase, 1)
        XCTAssertEqual(rig.status.count, 0)

        rig.hit(4)
        XCTAssertTrue(cd_routeImpact(rig.dsp, rig.route(5), rig.time, rig.time, 0.5))
        rig.render(24_000)
        XCTAssertEqual(rig.events().map(\.zone), [4, 5])
        XCTAssertEqual(rig.status.phase, 2)
        XCTAssertEqual(rig.status.count, 1)
        XCTAssertEqual(rig.status.progress, 0.5, accuracy: 0.001)
        rig.render(24_001)
        let repeated = rig.events()
        XCTAssertEqual(repeated.map(\.zone), [4])
        XCTAssertTrue(repeated.allSatisfy(\.looped))
    }

    func testLastSampleIsRecordedButLiveDownbeatAndLaterHitsNeverOverdub() {
        let rig = Rig()
        XCTAssertTrue(cd_armLoop(rig.dsp, 240))
        rig.hit(1)
        rig.render(47_999)
        rig.hit(2)
        rig.render(1)
        rig.hit(3)
        rig.render(1)
        let boundary = rig.events()
        XCTAssertEqual(boundary.filter { !$0.looped }.map(\.zone), [1, 2, 3])
        XCTAssertEqual(boundary.filter(\.looped).map(\.zone), [1])
        rig.hit(4)
        rig.render(48_000)
        let next = rig.events()
        XCTAssertEqual(next.filter { !$0.looped }.map(\.zone), [4])
        XCTAssertEqual(next.filter(\.looped).map(\.zone), [2, 1])
        rig.render(48_000)
        XCTAssertEqual(rig.events().map(\.zone), [2, 1])
        XCTAssertEqual(rig.status.count, 2)
    }

    func testClearRearmAndPrepareDiscardOldAndPendingHits() {
        let rig = Rig()
        XCTAssertTrue(cd_armLoop(rig.dsp, 30))
        rig.hit(1)
        rig.render(64)
        XCTAssertEqual(rig.status.phase, 2)
        XCTAssertTrue(cd_armLoop(rig.dsp, 300))
        rig.hit(2)
        rig.render(38_401)
        XCTAssertEqual(rig.events().filter(\.looped).map(\.zone), [2])
        XCTAssertEqual(rig.status.phase, 3)
        XCTAssertTrue(cd_clearLoop(rig.dsp))
        XCTAssertEqual(rig.status.phase, 3)
        XCTAssertTrue(rig.render(38_401).allSatisfy { $0 == 0 })
        XCTAssertEqual(rig.status.phase, 0)
        XCTAssertEqual(rig.status.count, 0)
        XCTAssertTrue(rig.events().isEmpty)

        XCTAssertTrue(cd_armLoop(rig.dsp, 300))
        rig.hit(3)
        rig.render(64)
        rig.hit(4)
        cd_prepare(rig.dsp, rig.rate, rig.rate)
        XCTAssertEqual(rig.status.phase, 0)
        XCTAssertEqual(rig.status.count, 0)
        XCTAssertFalse(rig.status.full)
        XCTAssertTrue(rig.render(38_401).allSatisfy { $0 == 0 })
        XCTAssertTrue(rig.events().isEmpty)
    }

    func testOverflowKeepsFirst128HitsAndReportsFullOnlyOnExcess() {
        let rig = Rig()
        XCTAssertTrue(cd_armLoop(rig.dsp, 240))
        let zones = (0..<128).map { Int32($0) }
        for zone in zones {
            rig.hit(zone)
            rig.render(16)
        }
        XCTAssertEqual(rig.status.count, 128)
        XCTAssertFalse(rig.status.full)
        rig.hit(128)
        rig.render(16)
        XCTAssertEqual(rig.events().map(\.zone), zones + [128])
        XCTAssertEqual(rig.status.count, 128)
        XCTAssertTrue(rig.status.full)
        rig.render(48_000 - rig.frame)
        for _ in 0..<17 { rig.render(128) }
        let repeated = rig.events()
        XCTAssertEqual(repeated.map(\.zone), zones)
        XCTAssertTrue(repeated.allSatisfy(\.looped))
        XCTAssertEqual(cd_dropped(rig.dsp), 0)
        XCTAssertTrue(cd_clearLoop(rig.dsp))
        rig.render(32)
        XCTAssertFalse(rig.status.full)
        XCTAssertEqual(rig.status.count, 0)
    }

    func testFirstHitRealignsAnAlreadyRunningSilentMetronome() {
        let rig = Rig()
        cd_controls(rig.dsp, 1, 0.016, 137, 0)
        rig.render(7217)
        XCTAssertEqual(cd_beatOrigin(rig.dsp, 137), 10, accuracy: 1e-9)
        XCTAssertTrue(cd_armLoop(rig.dsp, 137))
        rig.render(431)
        let start = rig.time
        rig.hit(0)
        rig.render(256)
        XCTAssertEqual(cd_beatOrigin(rig.dsp, 137), start, accuracy: 1e-9)
        rig.render(Int(ceil(240 * rig.rate / 137)))
        let played = rig.events()
        XCTAssertEqual(played.count, 2)
        XCTAssertEqual(cd_beatOrigin(rig.dsp, 137), played.last?.output ?? 0, accuracy: 1 / rig.rate)
    }

    func testSwiftWrapperPublishesManualAndRepeatedEventsSeparately() throws {
        let audio = DrumAudio()
        XCTAssertTrue(audio.configure(.starter))
        XCTAssertFalse(audio.armLoop(bpm: Int.max))
        XCTAssertTrue(audio.armLoop(bpm: 240))
        var time = 100.0
        func render(_ frames: Int) {
            let pcm = [Float](repeating: 0, count: frames)
            var left = pcm
            var right = pcm
            pcm.withUnsafeBufferPointer {
                audio.simulate($0, at: time, scene: nil, left: &left, right: &right)
            }
            time += Double(frames) / 48_000
        }
        render(64)
        XCTAssertEqual(audio.padLoop, .armed)
        XCTAssertTrue(audio.play(1, velocity: 90, time: time))
        render(128)
        XCTAssertEqual(audio.padLoop, .recording(1, full: false))
        XCTAssertFalse(try XCTUnwrap(audio.poll()).looped)
        for _ in 0..<375 { render(128) }
        XCTAssertEqual(audio.padLoop, .playing(1, full: false))
        let repeated = try XCTUnwrap(audio.poll())
        XCTAssertTrue(repeated.looped)
        XCTAssertEqual(repeated.zone, 1)
        XCTAssertEqual(repeated.velocity, 90)
        XCTAssertNil(audio.poll())
        XCTAssertTrue(audio.clearLoop())
        render(128)
        XCTAssertEqual(audio.padLoop, .idle)
        XCTAssertFalse(audio.running)
    }

    func testEnablingBeatGuideHalfwayThroughLoopKeepsOriginalDownbeat() {
        let rig = Rig()
        // The user has a nonzero click volume but has not enabled the click.
        cd_controls(rig.dsp, 1, 0.016, 0, 1)
        XCTAssertTrue(cd_armLoop(rig.dsp, 120))
        rig.hit(0)
        XCTAssertTrue(rig.render(51_000).dropFirst().allSatisfy { $0 == 0 })
        XCTAssertTrue(cd_beatOrigin(rig.dsp, 120).isNaN)
        cd_controls(rig.dsp, 1, 0.016, 120, 0)
        rig.render(1)
        XCTAssertEqual(cd_beatOrigin(rig.dsp, 120), 10, accuracy: 1e-10)
        rig.render(45_000)
        XCTAssertEqual(cd_beatOrigin(rig.dsp, 120), 12, accuracy: 1e-10)
    }
}
