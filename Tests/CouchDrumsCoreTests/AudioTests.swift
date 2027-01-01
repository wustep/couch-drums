import DrumDSP
import XCTest

@testable import CouchDrumsCore

final class AudioTests: XCTestCase {
    func testReturningHandNeedsACloserPreviousCrossing() {
        for returning in [false, true] {
            XCTAssertFalse(cd_preferShortMotion(-.infinity, 1.25, 1.125, returning))
            XCTAssertFalse(cd_preferShortMotion(1, 1.25, 1.125, returning))
            XCTAssertFalse(cd_preferShortMotion(1, 1.25, 1.125.nextUp, returning))
            XCTAssertEqual(cd_preferShortMotion(1, 1.25, 1.125.nextDown, returning), returning)
            XCTAssertTrue(cd_preferShortMotion(1.125, 1.25, 1.125, returning))
            XCTAssertTrue(cd_preferShortMotion(1.2, 1.25, 1.125, returning))
        }
    }

    func testQueuedAttacksCarrySeparatePredecessorsAcrossTheRenderBoundary() {
        let kit = cd_createEmpty()
        defer { cd_destroy(kit) }
        let sample = cd_import(kit, [0.125, 0], 2, 48_000)
        let a = CDRoute(zone: 0, sample: sample, level: 1, pan: 0, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
        var b = a
        b.zone = 1
        for q: Int32 in [32, 64] {
            cd_prepare(kit, 48_000, 48_000)
            cd_settings(kit, 0.01, 0, 0, 0, true)
            XCTAssertFalse(cd_reboundScene(kit, a, 0, b, -1, 0, false))
            XCTAssertFalse(cd_reboundScene(kit, a, -1, b, -1, .nan, false))
            XCTAssertTrue(cd_reboundScene(kit, a, -1, b, -1, 0, false))
            var samples = [Float](repeating: 0, count: Int(q))
            var left = samples, right = samples
            samples[0] = 0.65
            cd_input(kit, samples, q, 0)
            cd_input(kit, samples, q, 0.085)
            cd_output(kit, &left, &right, q, 0.1)
            var event = CDEvent()
            for (zone, time) in [(Int32(0), 0.0), (1, 0.085)] {
                XCTAssertTrue(cd_poll(kit, &event))
                XCTAssertEqual(event.time, time)
                XCTAssertEqual(event.zone, zone)
                XCTAssertEqual(event.originalPairZone, -1)
            }
            XCTAssertFalse(cd_poll(kit, &event))
        }
    }

    func testFirstCrossingUsesInputSampleClock() throws {
        var detector = OnsetDetector()
        var samples = [Float](repeating: 0, count: 64)
        samples[17] = 0.5
        let hit = samples.withUnsafeBufferPointer { detector.process($0, time: 2, rate: 44100) }
        XCTAssertEqual(try XCTUnwrap(hit?.time), 2 + 17.0 / 44100, accuracy: 1e-8)
        XCTAssertEqual(hit?.peak, 0.5)
    }
    func testQuietRoomAndRefractory() {
        var detector = OnsetDetector()
        var times = [Double]()
        for i in 0..<120 {
            var x = [Float](repeating: 0.004, count: 64)
            if [5, 9, 51, 100].contains(i) { x[0] = 0.7 }
            if let hit = x.withUnsafeBufferPointer({
                detector.process($0, time: Double(i) * 64 / 48000, rate: 48000)
            }) {
                times.append(hit.time)
            }
        }
        XCTAssertEqual(times.count, 3)
    }
    func testReferenceGatesBleedButNotStrongerStrike() {
        for (peak, accepted) in [(Float(0.11), false), (0.9, true)] {
            var detector = OnsetDetector()
            var x = [Float](repeating: 0, count: 64)
            x[0] = peak
            let hit = x.withUnsafeBufferPointer { detector.process($0, time: 0, rate: 48000, reference: 0.14) }
            XCTAssertEqual(hit != nil, accepted)
        }
    }
    func testVelocityClampsAndCurves() {
        let linear = Calibration(soft: 0.1, hard: 0.9, curve: 1)
        XCTAssertEqual(linear.velocity(-1), 0)
        XCTAssertEqual(linear.velocity(0.1), 0)
        XCTAssertEqual(linear.velocity(0.5), 64)
        XCTAssertEqual(linear.velocity(1.3), 127)
        XCTAssertGreaterThan(Calibration(soft: 0.1, hard: 0.9, curve: 0.5).velocity(0.35), linear.velocity(0.35))
        let ramp = (0...100).map { linear.velocity(Float($0) / 100) }
        XCTAssertEqual(ramp, ramp.sorted())
    }
    func testMixerAndRealRenderReference() throws {
        let s = cd_create()
        defer { cd_destroy(s) }
        let route = CDRoute(zone: 4, sample: 2, level: 1, pan: -1, tuning: 0, soft: 0.001, hard: 0.3, curve: 0.75, damping: 0)
        var other = route
        other.zone = -1
        func render(_ time: Double) -> [Float] {
            var l = [Float](repeating: 0, count: 64)
            var r = l
            cd_output(s, &l, &r, 64, time)
            XCTAssertTrue(r.allSatisfy { $0 == 0 })
            XCTAssertTrue(l.allSatisfy { $0.isFinite && abs($0) <= 1 })
            return l
        }
        cd_settings(s, 0.008, 0.050, 0.7, 0, true)
        XCTAssertTrue(cd_focus(s, route, other))
        XCTAssertTrue(cd_play(s, route, 115, 1))
        let first = render(1)
        var event = CDEvent()
        XCTAssertTrue(cd_poll(s, &event))
        XCTAssertEqual(event.velocity, 115)
        XCTAssertFalse(event.mic)
        XCTAssertGreaterThan(first.map(abs).max()!, 0.05)
        var echo = first.map { $0 * 0.38 }
        cd_input(s, &echo, 64, 1.05)
        _ = render(1.052)
        XCTAssertFalse(cd_poll(s, &event))
        var strike = [Float](repeating: 0, count: 64)
        strike[0] = 1
        cd_input(s, &strike, 64, 1.2)
        _ = render(1.204)
        XCTAssertTrue(cd_poll(s, &event))
        XCTAssertTrue(event.mic)
        XCTAssertEqual(event.output - event.time, 0.004, accuracy: 1e-6)
        XCTAssertEqual(event.zone, 4)
        cd_prepare(s, 48000, 48000)
        XCTAssertTrue(cd_play(s, route, 115, 2))
        XCTAssertNotEqual(render(2), first)
        var custom = [Float]([1, 0.5, 0.25, 0])
        var imported = route
        imported.sample = cd_import(s, &custom, 4, 48000)
        XCTAssertEqual(imported.sample, Int32(Kit.allCases.count * Instrument.allCases.count))
        cd_prepare(s, 48000, 48000)
        XCTAssertTrue(cd_play(s, imported, 127, 3))
        XCTAssertEqual(Array(render(3).prefix(4)), custom)
    }
    func testDelayedFocusAndCaptureClock() {
        let s = cd_create()
        defer { cd_destroy(s) }
        cd_settings(s, 0.01, 0.004, 0, 0.02, true)
        cd_record(s, true)
        var samples = [Float](repeating: 0, count: 64)
        samples[2] = 1
        cd_input(s, &samples, 64, 2)
        var block = CDAudio()
        XCTAssertTrue(cd_read(s, &block))
        XCTAssertEqual(block.time, 2)
        XCTAssertEqual(block.count, 64)
        XCTAssertFalse(cd_read(s, &block))
        var l = samples
        var r = samples
        var event = CDEvent()
        cd_output(s, &l, &r, 64, 2.004)
        XCTAssertFalse(cd_poll(s, &event))
        var route = CDRoute(zone: 1, sample: 10, level: 1, pan: 0, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
        var empty = route
        empty.zone = -1
        route.zone = 7
        cd_focus(s, route, empty)
        cd_output(s, &l, &r, 64, 2.022)
        XCTAssertTrue(cd_poll(s, &event))
        XCTAssertEqual(event.zone, 7)
        XCTAssertEqual(cd_dropped(s), 0)
    }
}

extension AudioTests {
    func testThreeLayerRoundRobinCycleAndStereo() {
        let s = cd_create()
        defer { cd_destroy(s) }
        let route = CDRoute(zone: 0, sample: 20, level: 1, pan: 1, tuning: 0, soft: 0.001, hard: 0.3, curve: 1, damping: 0)
        func waveform(_ velocity: Int32) -> [Float] {
            cd_prepare(s, 48000, 48000)
            cd_play(s, route, velocity, 1)
            var l = [Float](repeating: 0, count: 128)
            var r = l
            cd_output(s, &l, &r, 128, 1)
            XCTAssertTrue(l.allSatisfy { $0 == 0 })
            return r
        }
        for velocity: Int32 in [32, 80, 110] {
            let a = waveform(velocity)
            let b = waveform(velocity)
            let c = waveform(velocity)
            XCTAssertNotEqual(a, b)
            XCTAssertNotEqual(a, c)
            XCTAssertEqual(a, waveform(velocity))
        }
    }
    func testBleedOutsideWindowAndGapRecovery() {
        var detector = OnsetDetector()
        let loud = [Float](repeating: 0.7, count: 64)
        let soft = [Float](repeating: 0.035, count: 64)
        XCTAssertNil(loud.withUnsafeBufferPointer { detector.process($0, time: 4, rate: 48000, reference: 0.8) })
        XCTAssertNotNil(soft.withUnsafeBufferPointer { detector.process($0, time: 4.4, rate: 48000) })
    }
}
