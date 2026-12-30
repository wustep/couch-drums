import XCTest

@testable import CouchDrumsCore

final class DenseTests: XCTestCase {
    func testFastFlamsRejectSmallerReboundAndRespectCustomGuard() {
        for q in [32, 64] {
            var x = [Float](repeating: 0, count: 6400)
            for i in [19, 979, 2227, 3859] { x[i] = 0.65 }
            x[4850] = 0.09
            func detect(_ guardTime: Double) -> [Int] {
                var detector = OnsetDetector(refractory: guardTime)
                return stride(from: 0, to: x.count, by: q).compactMap { i in
                    x.withUnsafeBufferPointer { p -> Int? in
                        let hit = detector.process(
                            UnsafeBufferPointer(rebasing: p[i..<i + q]), time: Double(i) / 48000, rate: 48000)
                        return hit.map { Int(($0.time * 48000).rounded()) }
                    }
                }
            }
            XCTAssertEqual(detect(Setup.desk.guardSeconds), [19, 979, 2227, 3859])
            XCTAssertEqual(detect(0.055), [19, 3859])
        }
    }

    func testSeparateMotionPatchesRecoverThreeHandsAndIgnoreDuplicatedTemplates() throws {
        let blank = GrayFrame(width: 160, height: 96, pixels: .init(repeating: 0, count: 15360), time: 0)
        var zones = Array(Setup.desk.zones.prefix(3))
        func gesture(_ taps: [Int]) -> SceneMotion {
            var pixels = blank.pixels
            for i in taps {
                for x in (20 + 56 * i)..<(28 + 56 * i) {
                    for y in 44..<52 { pixels[160 * y + x] = 200 }
                }
            }
            var map = SceneMotion()
            let f = GrayFrame(width: 160, height: 96, pixels: pixels, time: 0.033)
            map.advance(f, previous: blank, exposure: 0)
            return map
        }
        for i in zones.indices {
            let x = Double(24 + i * 56) / 160
            zones[i].points = [Point(x - 0.07, 0.42), Point(x + 0.07, 0.42),
                                Point(x + 0.07, 0.58), Point(x - 0.07, 0.58)]
            zones[i].visual = try XCTUnwrap(VisualProfile(examples: Array(repeating: gesture([i]).vector, count: 6)))
        }
        XCTAssertEqual(Set(gesture([0, 1, 2]).match(zones, fallback: [])), [0, 1, 2])
        XCTAssertEqual(gesture([1]).match(zones, fallback: []), [1])
        zones[1].visual = zones[0].visual
        XCTAssertEqual(gesture([0]).match(zones, fallback: []), [0])
        zones[2].cameraOnly = true
        XCTAssertEqual(gesture([0, 2]).match(zones, fallback: []), [0])
    }

    func testStackedTipsStaySeparateEvenWhenTheirColumnsCoincide() {
        var sparse = SparseApproach()
        let blank = [UInt8](repeating: 0, count: 200 * 100)
        var pixels = blank
        var zones = Array(Setup.desk.zones.prefix(2))
        for i in zones.indices {
            let y = i * 40 + 30
            let cy = Double(y) / 100
            zones[i].points = [Point(0.4, cy - 0.1), Point(0.6, cy - 0.1), Point(0.5, cy + 0.2)]
            for row in y - 10...y { for x in 96...104 { pixels[row * 200 + x] = 240 } }
        }
        let frame = GrayFrame(width: 200, height: 100, pixels: pixels, time: 1)
        XCTAssertEqual(sparse.project(frame, resting: blank, dt: 1.0 / 60, lag: 0, zones: zones), [0, 1])
    }

    func testUnsafeSurfaceOverridesAndSetupAdvice() throws {
        var setup = Setup.desk
        setup.useSurfaceAudio = true
        let x = ModalImpacts.render(surface: 1, seed: 14)
        let sample = try XCTUnwrap(SurfaceSignature(samples: x, rate: 48000))
        let sound = try XCTUnwrap(SurfaceSignature.learn(Array(repeating: sample, count: 6)))
        XCTAssertNil(SurfaceSignature(samples: x, rate: 48000, monitorBound: 1))
        setup.zones[0].acoustic = sound
        setup.zones[1].acoustic = sound
        setup.zones[1].points = setup.zones[0].points
        XCTAssertEqual(setup.surfaceRoutes(visual: [1], signature: sample), [1])
        XCTAssertEqual(setup.surfaceRoutes(visual: [], signature: sample), [])
        let tips = setup.guidance(for: 0).joined()
        XCTAssertTrue(tips.contains("Overlaps") && tips.contains("Light") && tips.contains("Sounds like"))
        let vector = [Float](repeating: 1, count: SceneMotion.width)
        setup.zones[0].visual = VisualProfile(examples: [vector])
        setup.zones[1].visual = setup.zones[0].visual
        XCTAssertTrue(setup.guidance(for: 0).joined().contains("Looks like"))
    }

    func testSixTapLevelIsRobustPortableAndIndependentOfRouting() throws {
        var kit = Setup.desk
        kit.zones = Array(kit.zones.prefix(2))
        XCTAssertEqual(try Setup.read(kit.json()).strikeFloor, 0)
        var guide = SurfaceGuide()
        for (i, amplitude) in [Float(1), 0.01, 0.3, 0.4, 0.2, 0.3].enumerated() {
            let level = try XCTUnwrap(SurfaceSignature(samples: [Float](repeating: amplitude, count: 240), rate: 48000))
            guide.observe(time: Double(i), signature: level, vector: nil)
            guide.observe(time: Double(i) + 0.03, signature: level, vector: nil)
        }
        guide.apply(to: &kit.zones[0])
        XCTAssertEqual(try XCTUnwrap(kit.zones[0].guideRMS), 0.3, accuracy: 0.0001)
        XCTAssertEqual(kit.strikeFloor, 2 * kit.threshold)
        kit.zones[1].guideRMS = 0.15
        XCTAssertEqual(kit.strikeFloor, 0.1, accuracy: 0.0001)
        kit.zones.reverse()
        kit.zones[0].instrument = .crash1
        kit.zones[0].id = "other"
        kit.zones[0].name = "Desk"
        kit.zones[1].acoustic = nil
        kit.useSurfaceAudio = true
        XCTAssertEqual(try Setup.read(kit.json()).strikeFloor, 0.1, accuracy: 0.0001)
        kit.zones[0].cameraOnly = true
        XCTAssertEqual(kit.strikeFloor, 0.2, accuracy: 0.0001)
        kit.threshold *= 0.5
        XCTAssertEqual(kit.strikeFloor, 0.1, accuracy: 0.0001)
        kit.zones[1].forgetGuide()
        XCTAssertEqual(kit.strikeFloor, 0)
        kit.zones[0].guideRMS = 1.1
        XCTAssertThrowsError(try kit.validate())
        kit.resetControls()
        XCTAssertTrue(kit.zones.allSatisfy { $0.guideRMS == nil })
    }

    func testGuideRejectsHandlingAndSlowEdgesWithoutConsumingAFlam() throws {
        var kit = Setup.desk
        kit.bleedRejection = false
        for i in kit.zones.indices { kit.zones[i].guideRMS = 0.3 }
        for quantum in [32, 64] {
            // A brush, a sharp but very weak tick, then two strokes 20 ms apart.
            var pcm = [Float](repeating: 0, count: 6400)
            for i in 0..<32 {
                pcm[128 + i] = 0.01 * Float(i)
                pcm[191 - i] = pcm[128 + i]
            }
            pcm[3000] = 0.045
            pcm[3180] = 0.75
            pcm[4140] = 0.70
            var detector = OnsetDetector(setup: kit)
            var times = [Int]()
            let live = DrumAudio()
            live.configure(kit)
            var left = [Float](repeating: 0, count: quantum)
            var right = left
            var heard = [Int]()
            pcm.withUnsafeBufferPointer { buffer in
                for i in stride(from: 0, to: pcm.count, by: quantum) {
                    let x = UnsafeBufferPointer(rebasing: buffer[i..<i + quantum])
                    let t = 1 + Double(i) / 48000
                    if let hit = detector.process(x, time: t, rate: 48000) {
                        times.append(Int(((hit.time - 1) * 48000).rounded()))
                    }
                    live.simulate(x, at: t, scene: Focus([0]), left: &left, right: &right)
                    while let hit = live.poll() { heard.append(Int(((hit.input - 1) * 48000).rounded())) }
                }
            }
            XCTAssertEqual(times, [3180, 4140])
            XCTAssertEqual(heard, times)
            live.configure(kit, calibrating: true)
            let tick = Array(pcm[2992..<2992 + quantum])
            tick.withUnsafeBufferPointer {
                live.simulate($0, at: 2, scene: Focus([0]), left: &left, right: &right)
            }
            XCTAssertNotNil(live.poll())
        }
    }

    func testSoftContactNeedsRecentDeliveredPadMotionEvenWithLookAhead() throws {
        var kit = Setup.desk
        kit.zones = Array(kit.zones.prefix(1))
        kit.zones[0].points = [Point(0.1, 0.1), Point(0.5, 0.1), Point(0.5, 0.6), Point(0.1, 0.6)]
        kit.zones[0].guideRMS = 0.3
        kit.lookAhead = 0.040
        var metadata = Session(setup: kit, rate: 48000)
        metadata.width = 160
        metadata.height = 90
        metadata.frameTimes = [0.0, 0.033]
        var pcm = [Float](repeating: 0, count: 9600)
        let blank = [UInt8](repeating: 16, count: 160 * 90)
        var moved = blank
        for y in 10..<46 { for x in 30..<70 { moved[y * 160 + x] = 220 } }
        var take = try Replay(session: metadata, frames: Data(blank + moved), mic: pcm)
        // Movement alone cannot trigger the microphone.
        XCTAssertEqual(try Evaluation().run(take).onsets, [])
        pcm[4320] = 0.09
        take.mic = pcm
        XCTAssertEqual(try Evaluation().run(take).onsets, [0.09])
        // The frame is available before the routing deadline, but after the attack.
        take.session.frameArrivals = [0.0, 0.100]
        XCTAssertEqual(try Evaluation().run(take).onsets, [])
        take.session.frameArrivals = nil
        take.frames = Data(blank + blank)
        XCTAssertEqual(try Evaluation().run(take).onsets, [])
        take.frames = Data(blank + moved)
        take.mic[4320] = 0
        take.mic[7200] = 0.09
        XCTAssertEqual(try Evaluation().run(take).onsets, [])
    }
}
