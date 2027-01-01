import XCTest

@testable import CouchDrumsCore

final class OpposingStrokeTests: XCTestCase {
    /// The right hand descends and has just begun to rebound. The last
    /// interval alone points toward the left. Both pads share one guide.
    private func frames(
        down: Int = 1, inverted: Bool = false, times: [Double] = [0, 0.04, 0.08],
        other: Int = -1
    ) -> [GrayFrame] {
        times.enumerated().map { phase, time in
            let step = phase == 0 ? 0 : 30
            var pixels = [UInt8](repeating: UInt8((inverted ? 200 : 20) + step), count: 160 * 96)
            for pad in 0..<2 {
                let dy = (pad == down ? 1 : other) * [-2, 1, 0][phase]
                for y in (34 + dy)..<(58 + dy) {
                    for x in 24..<56 { pixels[y * 160 + pad * 80 + x] = UInt8((inverted ? 20 : 200) + step) }
                }
            }
            return GrayFrame(width: 160, height: 96, pixels: pixels, time: time)
        }
    }

    private func setup(_ images: [GrayFrame], inset: Double = 0.05) throws -> Setup {
        var setup = Setup(name: "Hands", zones: [0, 1].map { i in
            let x = 0.5 * Double(i)
            return Zone(id: String(i), name: "Pad", instrument: .snare, points: [
                Point(x + inset, 0.2), Point(x + 0.5 - inset, 0.2),
                Point(x + 0.5 - inset, 0.8), Point(x + inset, 0.8),
            ])
        })
        setup.anchor = false
        let camera = MotionTracker(setup)
        for image in images { _ = camera.process(image) }
        var visual = try XCTUnwrap(VisualProfile(examples: [try XCTUnwrap(camera.visualExample(zone: 0))]))
        visual.descent = .confirmed
        for i in setup.zones.indices { setup.zones[i].visual = visual }
        return setup
    }

    private func vote(_ setup: Setup, _ images: [GrayFrame], lag: Double = 0) throws -> [String] {
        let camera = MotionTracker(setup)
        let result = try XCTUnwrap(images.map { camera.process($0, lag: lag) }.last)
        return result.focus.map { setup.zones[$0].id }
    }

    func testReboundWithSharedGuideRespectsDirectionContrastAndOrder() throws {
        for fps in [25.0, 30.0, 30_000.0 / 1001] {
            for down in [0, 1] {
                for inverted in [true, false] {
                    let images = frames(down: down, inverted: inverted, times: [0, 1 / fps, 2 / fps])
                    var pads = try setup(images)
                    XCTAssertEqual(try vote(pads, images), [String(down)])
                    pads.zones.reverse()
                    XCTAssertEqual(try vote(pads, images), [String(down)])
                }
            }
        }
    }

    func testSharedEdgeIsAllowedButOverlapAndEnsembleAreProtected() throws {
        let images = frames()
        var pads = try setup(images, inset: 0)
        XCTAssertEqual(try vote(pads, images), ["1"])
        XCTAssertTrue(pads.chordPartners(for: 0).isEmpty)
        pads.ensemble = true
        XCTAssertEqual(try vote(pads, images), ["0"])
        pads.ensemble = false
        pads.trigger = .camera
        XCTAssertEqual(try vote(pads, images), ["0"])
        pads = try setup(images, inset: -0.01)
        XCTAssertEqual(try vote(pads, images), ["0"])
    }

    func testDistinctGuidesKeepTheirWinnerAndEvidence() throws {
        let images = frames()
        var pads = try setup(images)
        var distinct = [Float](repeating: 0, count: SceneMotion.width)
        distinct[0] = 1
        pads.zones[1].visual = try XCTUnwrap(VisualProfile(examples: [distinct]))
        XCTAssertEqual(pads.chordPartners(for: 0).count, 1)
        XCTAssertEqual(try vote(pads, images), ["0"])
        let camera = MotionTracker(pads)
        for image in images { _ = camera.process(image) }
        let observation = try XCTUnwrap(camera.guideObservation(lag: 0))
        XCTAssertEqual(observation.descending, "1")
        XCTAssertEqual(observation.classify(pads.zones, ensemble: nil), [0])
        pads.zones[1].visual = pads.zones[0].visual
        XCTAssertEqual(observation.classify(pads.zones, ensemble: nil), [1])
        XCTAssertEqual(observation.classify(pads.zones.reversed(), ensemble: nil), [0])
        XCTAssertEqual(observation.classify(pads.zones, ensemble: .open), [0])
    }

    func testCorrectedPadDoesNotCarryTheRejectedVisualDisadvantageIntoSurfaceAudio() throws {
        let images = frames()
        var pads = try setup(images)
        var rival = try XCTUnwrap(pads.zones[0].visual?.template)
        rival[0] = 0.5
        pads.zones[1].visual = try XCTUnwrap(VisualProfile(examples: [rival]))
        func lastScene() throws -> Focus {
            let tracker = MotionTracker(pads)
            return try XCTUnwrap(images.map { tracker.process($0).scene }.last)
        }
        let ordinary = try lastScene()
        XCTAssertEqual(ordinary.zones, [0])
        let best = try XCTUnwrap(ordinary.evidence[0])
        XCTAssertGreaterThan(best, try XCTUnwrap(ordinary.evidence[1]))
        pads.zones[1].visual?.descent = .confirmed
        let corrected = try lastScene()
        XCTAssertEqual(corrected.zones, [1])
        XCTAssertEqual(corrected.evidence, [0: best, 1: best])
        XCTAssertFalse(corrected.directContact)
        XCTAssertEqual(corrected.atOnset(previous: -.infinity, current: 0.084), corrected)
        XCTAssertEqual(corrected.atOnset(previous: 0, current: 0.084), ordinary)
        XCTAssertEqual(corrected.atOnset(previous: 0.04, current: 0.084), ordinary)
        XCTAssertEqual(corrected.filter { _ in true }, corrected)
        XCTAssertNil(corrected.filter { $0 == 1 }.rebound)
        XCTAssertNil(corrected.filter { $0 == 0 }.rebound)

        func sample(_ i: Int, seed: Int) throws -> SurfaceSignature {
            let pcm = ModalImpacts.render(surface: i * 2, seed: UInt32(seed))
            return try XCTUnwrap(SurfaceSignature(samples: pcm, rate: 48000))
        }
        for i in pads.zones.indices {
            let taps = try (0..<6).map { try sample(i, seed: $0) }
            pads.zones[i].acoustic = try XCTUnwrap(SurfaceSignature.learn(taps))
        }
        XCTAssertEqual(pads.surfaceRoutes(focus: corrected, signature: try sample(0, seed: 101)), [1])
        pads.useSurfaceAudio = true
        XCTAssertEqual(pads.surfaceRoutes(focus: corrected, signature: nil), [1])
        for i in pads.zones.indices {
            let heard = try sample(i, seed: 101)
            XCTAssertEqual(pads.surfaceRoutes(focus: corrected, signature: heard), [i])
        }
    }

    func testPreviousCrossingWithoutAPlayedPadStillEndsAnApproach() throws {
        let images = frames(times: [0.12, 0.16, 0.20])
        let pads = try setup(images)
        var session = Session(setup: pads, rate: 48_000)
        session.width = images[0].width
        session.height = images[0].height
        session.frameTimes = images.map(\.time)
        let pixels = Data(images.flatMap(\.pixels))
        for q in [32, 64] {
            var evaluation = Evaluation()
            evaluation.quantum = q
            // The first image is at 120 ms, the new hit at 204 ms. Its
            // rising then descending neighbor can explain a hit after 36 ms.
            for first in [480, 1727, 1729, 5760, 6400] {
                var mic = [Float](repeating: 0, count: 10240)
                mic[first] = 0.6
                mic[9792] = 0.6
                let trial = try evaluation.run(Replay(session: session, frames: pixels, mic: mic))
                XCTAssertEqual(trial.onsets.count, 2)
                XCTAssertEqual(trial.proposals.first?.zones, [])
                XCTAssertEqual(trial.hits.map(\.zone), [first < 1728 ? "1" : "0"])
                XCTAssertEqual(try XCTUnwrap(trial.hits.first).time, 0.204, accuracy: 1e-9)
            }
        }
    }

    func testLiveFallbackAlsoAppliesToTheFiveMillisecondWindow() throws {
        let images = frames(times: [1, 1.04, 1.08])
        let pads = try setup(images)
        let tracker = MotionTracker(pads)
        let scene = try XCTUnwrap(images.map { tracker.process($0).scene }.last)
        XCTAssertEqual(scene.rebound?.start, 1)
        XCTAssertEqual(scene.rebound?.returning, true)
        for q in [32, 64] {
            for acoustic in [false, true] {
                let engine = DrumAudio()
                XCTAssertTrue(engine.configure(pads))
                engine.captureSurfaces(acoustic)
                func tap(at time: Double, scene: Focus) -> [Played] {
                    engine.focus(scene)
                    var output = [Played]()
                    var pcm = [Float](repeating: 0, count: q)
                    var left = pcm, right = pcm
                    pcm[0] = 0.6
                    for i in stride(from: 0, to: 512, by: q) {
                        let t = time + Double(i) / 48_000
                        pcm.withUnsafeBufferPointer {
                            engine.simulate($0, at: t, scene: i == 0 ? scene : nil, left: &left, right: &right)
                        }
                        pcm[0] = 0
                        engine.processSurfaces(pads, now: t, learning: false) { _, _ in XCTFail() }
                        while let event = engine.poll() { output.append(event) }
                    }
                    return output
                }
                XCTAssertTrue(tap(at: 0.98, scene: Focus([])).isEmpty)
                let fallback = tap(at: 1.084, scene: scene)
                XCTAssertEqual(fallback.map(\.zone), [0])
                XCTAssertNil(fallback.first?.originalPairZone)
                XCTAssertEqual(fallback.first?.input, 1.084)
                XCTAssertEqual(tap(at: 1.2, scene: Focus([1, 0])).map(\.zone), [1, 0])
                XCTAssertEqual(engine.dropped, 0)
            }
        }
    }

    func testHighRateLateFrameOrGapCannotSupplyAnOlderStroke() throws {
        for times in [[0.0, 0.016, 0.032], [0, 0.1, 0.14], [0, 0.04, 0.14], [0, 0.04, 0.08]] {
            let images = frames(times: times)
            let pads = try setup(images)
            let lag = times[2] == 0.08 ? 0.08 : 0
            let camera = MotionTracker(pads)
            for image in images { _ = camera.process(image, lag: lag) }
            let sample = try XCTUnwrap(camera.guideObservation(lag: lag))
            XCTAssertNil(sample.descending)
            // The adjacent-frame winner can depend on the capture times.
            // Compare to the same tracker with two-frame analysis disabled.
            var control = pads
            control.trigger = .camera
            XCTAssertEqual(try vote(pads, images, lag: lag), try vote(control, images, lag: lag))
        }
    }

    func testStationaryOrParallelMotionCannotSupplyAContraryVote() throws {
        for other in [0, 1] {
            let images = frames(other: other)
            let camera = try MotionTracker(setup(images))
            for image in images { _ = camera.process(image) }
            XCTAssertNil(try XCTUnwrap(camera.guideObservation(lag: 0)).descending)
        }
    }

    func testOneFreshMovementAcrossBothPadsIsNotARebound() throws {
        var images = frames()
        images[1] = GrayFrame(width: 160, height: 96, pixels: images[0].pixels, time: 0.04)
        let camera = try MotionTracker(setup(images))
        for image in images { _ = camera.process(image) }
        XCTAssertNil(try XCTUnwrap(camera.guideObservation(lag: 0)).descending)
    }

    private func learn(_ pads: Setup, directions: [Int?]) -> SurfaceGuide {
        var guide = SurfaceGuide()
        for (i, down) in directions.enumerated() {
            let t = Double(i + 1)
            let camera = LiveAnalyzer(pads)
            camera.collect(1)
            var images = frames(down: down ?? 1, times: [t - 0.08, t - 0.04, t])
            if down == nil {
                images[1] = GrayFrame(width: 160, height: 96, pixels: images[0].pixels, time: t - 0.04)
            }
            for image in images { _ = camera.analyze(image, arrival: image.time) }
            guide.observe(time: t, signature: nil, camera: camera, deadline: t)
        }
        return guide
    }

    func testGuideNeedsAnObservedDescentAndOneContradictionVetoesEitherSide() throws {
        let images = frames()
        var pads = try setup(images)
        for i in pads.zones.indices { pads.zones[i].visual?.descent = nil }
        let old = try JSONEncoder().encode(pads)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("descent"))
        XCTAssertEqual(try vote(JSONDecoder().decode(Setup.self, from: old), images), ["0"])

        let supported = learn(pads, directions: [1, 1, 1, 1, 1, 1])
        supported.apply(to: &pads.zones[1])
        XCTAssertEqual(pads.zones[1].visual?.descent, .confirmed)
        let saved = try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(pads))
        XCTAssertEqual(try vote(saved, images), ["1"])
        XCTAssertEqual(supported.review(in: pads, index: 1)?.correct, 6)
        pads.zones[0].visual?.descent = .contradicted
        XCTAssertEqual(try vote(pads, images), ["0"])

        let mixed = learn(pads, directions: [1, 1, 0, 1, 1, 1])
        mixed.apply(to: &pads.zones[1])
        XCTAssertEqual(pads.zones[1].visual?.descent, .contradicted)
        let quiet = learn(pads, directions: [nil, nil, nil, nil, nil, nil])
        quiet.apply(to: &pads.zones[1])
        XCTAssertNil(pads.zones[1].visual?.descent)
    }

    func testHeldOutTapCannotBeItsOwnEvidence() throws {
        let images = frames()
        var pads = try setup(images)
        pads.zones[0].visual?.descent = nil
        let guide = learn(pads, directions: [1, nil, nil, nil, nil, nil])
        guide.apply(to: &pads.zones[1])
        XCTAssertEqual(pads.zones[1].visual?.descent, .confirmed)
        let review = try XCTUnwrap(guide.review(in: pads, index: 1))
        // Five fresh strokes are correctly identified by the usual route.
        // Only the first tap needs a second example of a rebound.
        XCTAssertEqual(review.correct, 5)
        XCTAssertEqual(review.wrong, ["0": 1])
        let repeated = learn(pads, directions: [1, 1, nil, nil, nil, nil])
        XCTAssertEqual(repeated.review(in: pads, index: 1)?.correct, 6)
    }

    func testNeutralPairCheckRequiresTwoLearnedMicrophonePads() throws {
        var pads = try setup(frames())
        let review = GuideReview(target: "1", results: Array(repeating: "1", count: 6))
        XCTAssertNil(review.weakPair(in: pads))
        XCTAssertEqual(pads.learnedPartner(for: review.target), "0")
        XCTAssertEqual(pads.learnedPartner(for: "0"), "1")
        XCTAssertNil(pads.learnedPartner(for: "missing"))
        pads.zones.reverse()
        XCTAssertEqual(pads.learnedPartner(for: review.target), "0")
        pads.zones.append(Setup.couch.zones[0])
        XCTAssertNil(pads.learnedPartner(for: review.target))
        pads.zones.removeLast()
        pads.trigger = .camera
        XCTAssertNil(pads.learnedPartner(for: review.target))
        pads.trigger = .fused
        pads.zones[0].cameraOnly = true
        XCTAssertNil(pads.learnedPartner(for: review.target))
        pads.zones[0].cameraOnly = false
        pads.zones[1].visual = nil
        XCTAssertNil(pads.learnedPartner(for: review.target))
    }

    func testWeakPairKeepsACheckAvailableWithoutNamingAMajorityRival() throws {
        var pads = try setup(frames())
        let weak = GuideReview(target: "1", results: ["1", "1", "0", "0", "0", nil])
        XCTAssertNil(weak.conflict)
        XCTAssertEqual(weak.weakPair(in: pads), "0")
        let tie = GuideReview(target: "1", results: ["1", "1", "1", "0", "0", "0"])
        XCTAssertEqual(tie.weakPair(in: pads), "0")
        XCTAssertNil(GuideReview(target: "1", results: ["1", "1", "1", "0"]).weakPair(in: pads))
        XCTAssertNil(GuideReview(target: "1", results: [nil, "0", "1"]).weakPair(in: pads))
        XCTAssertNil(GuideReview(target: "1", results: ["0", "0", "0", "1"]).weakPair(in: pads))
        pads.zones[0].cameraOnly = true
        XCTAssertNil(weak.weakPair(in: pads))
        pads.zones[0].cameraOnly = false
        pads.zones[0].forgetGuide()
        XCTAssertNil(weak.weakPair(in: pads))
        pads = try setup(frames())
        var third = pads.zones[0]
        third.id = "2"
        pads.zones.append(third)
        XCTAssertNil(weak.weakPair(in: pads))
    }
}
