import XCTest

@testable import CouchDrumsCore

final class SurfaceTests: XCTestCase {
    private func learned() throws -> Setup {
        var s = Setup.desk
        for i in 0..<4 {
            let hits = try (0..<6).map { seed in
                try XCTUnwrap(
                    SurfaceSignature(samples: ModalImpacts.render(surface: i, seed: UInt32(seed)), rate: 48000))
            }
            s.zones[i].acoustic = try XCTUnwrap(SurfaceSignature.learn(hits))
        }
        return s
    }
    func testLearnedMicWindowsRequireTwoDistinctProfilesAndConsent() throws {
        var s = try learned()
        XCTAssertNil(s.useSurfaceAudio)
        XCTAssertEqual(s.learnedSurfaces, 4)
        let wave = ModalImpacts.render(surface: 2, seed: 101)
        let foam = try XCTUnwrap(SurfaceSignature(samples: wave, rate: 48000))
        XCTAssertEqual(foam.classify(s.zones), 2)
        XCTAssertNil(foam.classify([s.zones[2]]))
        XCTAssertNil(foam.classify([s.zones[2], s.zones[2]]))
        XCTAssertNil(SurfaceSignature(samples: [], rate: 48000))
        XCTAssertNil(SurfaceSignature.learn([foam]))
        s.useSurfaceAudio = true
        XCTAssertEqual(try Setup.read(s.json()), s)
        s.resetControls()
        XCTAssertNil(s.useSurfaceAudio)
        XCTAssertEqual(s.learnedSurfaces, 0)
    }
    func testReplayCannotInvokeCalibratedSurfacePath() throws {
        var take = try Synthetic.scene(0, challenge: true)
        let before = try Evaluation().run(take)
        let training = try learned()
        take.session.setup.useSurfaceAudio = true
        for i in take.session.setup.zones.indices {
            take.session.setup.zones[i].acoustic = training.zones[i].acoustic
        }
        let after = try Evaluation().run(take)
        XCTAssertEqual(before.hits, after.hits)
        XCTAssertEqual(before.onsets, after.onsets)
    }
    func testRealCallbacksCaptureLearnAndRouteOnlyOptedInSingles() throws {
        var s = try learned()
        let engine = DrumAudio()
        engine.configure(s)
        let raw = ModalImpacts.render(surface: 2, seed: 101)
        func strike(_ t: Double, _ focus: [Int], capture: Bool, learning: Bool = false) -> (
            [Played], [SurfaceSignature]
        ) {
            engine.captureSurfaces(capture)
            engine.focus(focus)
            // This different route arrives inside the captured attack.
            // The opt-in path may only use the camera at the crossing.
            engine.focus(Focus([3], directContact: true), at: t + 0.002)
            var played = [Played]()
            var heard = [SurfaceSignature]()
            let pcm = [Float](repeating: 0, count: 19) + raw + [Float](repeating: 0, count: 1024)
            var left = [Float](repeating: 0, count: 32)
            var right = left
            for i in stride(from: 0, to: pcm.count - 32, by: 32) {
                let time = t + Double(i) / 48000
                pcm.withUnsafeBufferPointer { buf in
                    engine.simulate(
                        UnsafeBufferPointer(rebasing: buf[i..<i + 32]), at: time, scene: Focus(focus),
                        left: &left, right: &right)
                }
                engine.processSurfaces(s, now: time, learning: learning) { _, signature in heard.append(signature)
                }
                while let e = engine.poll() { played.append(e) }
            }
            return (played, heard)
        }
        let training = strike(1, [0], capture: true, learning: true)
        XCTAssertEqual(training.1.count, 1)
        XCTAssertEqual(training.1.first?.classify(s.zones), 2)
        XCTAssertTrue(training.0.isEmpty)
        XCTAssertEqual(strike(2, [0], capture: false).0.map(\.zone), [0])
        s.useSurfaceAudio = true
        let single = strike(3, [0], capture: true).0
        XCTAssertEqual(single.map(\.zone), [2])
        XCTAssertTrue(try XCTUnwrap(single.first).mic)
        XCTAssertGreaterThan(try XCTUnwrap(single.first).latency, 0.005)
        XCTAssertEqual(strike(4, [0, 4], capture: true).0.map(\.zone), [0, 4])
        XCTAssertEqual(engine.dropped, 0)
    }
    func testViewportPreservesFullFrameInBothOrientations() {
        for (w, h) in [(365.0, 460.0), (590.0, 336.0), (1072.0, 540.0)] {
            let v = CameraViewport(
                width: w, height: h, aspect: 1192.0 / 660, zones: Setup.couch.zones, mirrored: false,
                editing: false)
            XCTAssertEqual(v.visibleWidth, v.width)
            XCTAssertEqual(v.offset, 0)
            XCTAssertLessThanOrEqual(v.width, w)
            XCTAssertLessThanOrEqual(v.height, h + 0.00001)
            XCTAssertEqual(v.width / v.height, 1192.0 / 660, accuracy: 0.0001)
        }
    }
}

extension SurfaceTests {
    func testOwnKitLoopbackDoesNotTriggerOrHideDistinctImpact() throws {
        var setup = try learned()
        setup.useSurfaceAudio = true
        setup.bleedGain = 0.18
        // simulate renders 3.5 ms ahead. Delay actual kit output by 640 samples
        // before mixing it into the microphone, including all subsequent voices.
        setup.bleedDelay = 640.0 / 48000 - 0.0035
        let raw = ModalImpacts.render(surface: 2, seed: 101)
        for q in [32, 64] {
            let engine = DrumAudio()
            engine.configure(setup)
            engine.captureSurfaces(true)
            engine.focus([0])
            XCTAssertTrue(engine.play(0, velocity: 124, time: 1))
            var mic = [Float](repeating: 0, count: 14400 + 640)
            var left = [Float](repeating: 0, count: q)
            var right = left
            var events = [Played]()
            for i in stride(from: 0, to: 14400, by: q) {
                if i == 2496 {
                    XCTAssertGreaterThan(mic.map(abs).max()!, setup.threshold)
                    XCTAssertGreaterThan(mic[i..<i + 240].map(abs).max()!, 0.0001)
                    for j in raw.indices { mic[i + j] += raw[j] }
                }
                let t = 1 + Double(i) / 48000
                mic.withUnsafeBufferPointer { p in
                    engine.simulate(UnsafeBufferPointer(rebasing: p[i..<i + q]), at: t, scene: nil,
                                    left: &left, right: &right)
                }
                for j in 0..<q { mic[i + j + 640] = (left[j] + right[j]) * 0.07 }
                engine.processSurfaces(setup, now: t, learning: false) { _, _ in XCTFail() }
                while let e = engine.poll() { events.append(e) }
            }
            XCTAssertEqual(events.filter(\.mic).map(\.zone), [2])
            XCTAssertEqual(events.filter { !$0.mic }.map(\.zone), [0])
            XCTAssertEqual(engine.dropped, 0)
        }
    }
}
