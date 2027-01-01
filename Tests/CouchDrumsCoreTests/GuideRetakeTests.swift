import XCTest
@testable import CouchDrumsCore

final class GuideRetakeTests: XCTestCase {
    private func guide(samples: Int, taps: Int = 6, surface: Int) throws -> SurfaceGuide {
        var guide = SurfaceGuide()
        var vector = [Float](repeating: 0, count: SceneMotion.width)
        vector[surface] = 1
        for n in 0..<taps {
            let sound = try XCTUnwrap(SurfaceSignature(
                samples: ModalImpacts.render(surface: surface, seed: UInt32(n + 12)), rate: 48_000))
            guide.observe(time: Double(n) * 0.5, signature: sound, vector: n < samples ? vector : nil)
        }
        return guide
    }

    func testRetakeWithoutCameraProfilePreservesTheEntireGuideAndFloor() throws {
        var kit = Setup.tablePair
        for i in kit.zones.indices {
            try guide(samples: 6, surface: i).apply(to: &kit.zones[i])
        }
        kit.useSurfaceAudio = true
        kit.zones[0].visual?.descent = .confirmed
        let original = kit
        XCTAssertEqual(kit.learnedSurfaces, 2)
        XCTAssertNotNil(kit.zones[0].guideRMS)
        for n in 0...2 {
            let retake = try guide(samples: n, surface: 3)
            XCTAssertTrue(retake.complete)
            XCTAssertEqual(retake.motionCount, n)
            var candidate = original.zones[0]
            retake.apply(to: &candidate)
            XCTAssertNil(candidate.visual)
            XCTAssertNotEqual(candidate.acoustic, original.zones[0].acoustic)
            XCTAssertNotEqual(candidate.guideRMS, original.zones[0].guideRMS)
            XCTAssertFalse(retake.relearn(&kit.zones[0]))
            XCTAssertEqual(kit, original)
            XCTAssertEqual(kit.strikeFloor, original.strikeFloor)
        }
        XCTAssertEqual(try Setup.read(kit.json()), original)
    }

    func testUnfinishedRetakeNeverWritesAndUsableRetakesStillReplaceAllThreeParts() throws {
        let kit = Setup.tablePair
        var pad = kit.zones[0]
        try guide(samples: 6, surface: 1).apply(to: &pad)
        let saved = pad
        for n in 0...5 {
            XCTAssertFalse(try guide(samples: n, taps: n, surface: 0).relearn(&pad))
            XCTAssertEqual(pad, saved)
        }
        for n in 3...6 {
            var updated = saved, expected = saved
            let fresh = try guide(samples: n, surface: 0)
            fresh.apply(to: &expected)
            XCTAssertTrue(fresh.relearn(&updated))
            XCTAssertEqual(updated, expected)
            XCTAssertNotEqual(updated.visual, saved.visual)
            XCTAssertNotEqual(updated.acoustic, saved.acoustic)
            XCTAssertNotEqual(updated.guideRMS, saved.guideRMS)
        }
    }

    func testFirstGuideStillLearnsSoundAndFloorWhenNoMotionIsAvailable() throws {
        var pad = Setup.tablePair.zones[0]
        let quiet = try guide(samples: 0, surface: 1)
        XCTAssertTrue(quiet.relearn(&pad))
        XCTAssertNil(pad.visual)
        XCTAssertNotNil(pad.guideRMS)
        XCTAssertNotNil(pad.acoustic)
        XCTAssertTrue(try guide(samples: 6, surface: 2).relearn(&pad))
        XCTAssertTrue(pad.visual?.isScene == true)
    }

    func testMotionCounterRejectsStaleAndInvalidFramesAndDebouncesTheMic() throws {
        let kit = Setup.tablePair
        let camera = LiveAnalyzer(kit)
        camera.collect(0)
        let blank = [UInt8](repeating: 24, count: 160 * 96)
        var pixels = blank
        for y in 34..<58 {
            for x in 24..<56 { pixels[160*y+x] = 210 }
        }
        _ = camera.analyze(GrayFrame(width: 160, height: 96, pixels: blank, time: 1), arrival: 1)
        _ = camera.analyze(GrayFrame(width: 160, height: 96, pixels: pixels, time: 1.04), arrival: 1.04)
        var guide = SurfaceGuide()
        guide.observe(time: 1.05, signature: nil, camera: camera, deadline: 1.05)
        guide.observe(time: 1.10, signature: nil, camera: camera, deadline: 1.10)
        XCTAssertEqual(guide.count, 1)
        XCTAssertEqual(guide.motionCount, 1)
        guide.observe(time: 1.51, signature: nil, camera: camera, deadline: 1.51)
        guide.observe(time: 2, signature: nil, vector: [Float](repeating: 0, count: SceneMotion.width))
        guide.observe(time: 2.5, signature: nil, vector: [Float](repeating: 1, count: VisualProfile.width))
        guide.observe(time: 3, signature: nil, vector: [.nan])
        XCTAssertEqual(guide.count, 5)
        XCTAssertEqual(guide.motionCount, 1)
    }
}
