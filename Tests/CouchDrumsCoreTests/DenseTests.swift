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
}
