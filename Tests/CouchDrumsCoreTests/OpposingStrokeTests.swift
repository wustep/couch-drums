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
