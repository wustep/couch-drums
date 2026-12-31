import XCTest

@testable import CouchDrumsCore

final class FlowDirectionTests: XCTestCase {
    /// Equal silhouettes and vertical displacements in opposite directions.
    /// Both guides deliberately contain exactly the same brightness change.
    private func frame(_ down: Int, after: Bool, at time: Double, inverted: Bool = false) -> GrayFrame {
        var pixels = [UInt8](repeating: inverted ? 200 : 40, count: 160 * 96)
        for pad in 0..<2 {
            let offset = ((pad == down) == after) ? 1 : 0
            for y in (34 + offset)..<(58 + offset) {
                for x in 24..<56 { pixels[y * 160 + pad * 80 + x] = inverted ? 40 : 200 }
            }
        }
        return GrayFrame(width: 160, height: 96, pixels: pixels, time: time)
    }

    private func scene(_ down: Int, fps: Double = 30, inverted: Bool = false) -> SceneMotion {
        var motion = SceneMotion()
        motion.advance(
            frame(down, after: true, at: 1 / fps, inverted: inverted),
            previous: frame(down, after: false, at: 0, inverted: inverted), exposure: 0)
        return motion
    }

    private func guides(_ scene: SceneMotion) throws -> [Zone] {
        try [0, 1].map { i in
            let x = Double(i) * 0.5 + 0.05
            var pad = Zone(id: String(i), name: "Same", instrument: .snare, points: [
                Point(x, 0.2), Point(x + 0.4, 0.2), Point(x + 0.4, 0.8), Point(x, 0.8),
            ])
            pad.visual = try XCTUnwrap(VisualProfile(examples: [scene.vector]))
            return pad
        }
    }

    func testOpposingHandsChooseDescendingSideUnderEitherContrastAndPadOrder() throws {
        for fps in [25.0, 30.0, 30_000.0 / 1001] {
            for inverted in [true, false] {
                for down in [0, 1] {
                    let motion = scene(down, fps: fps, inverted: inverted)
                    let pads = try guides(motion)
                    for zones in [pads, Array(pads.reversed())] {
                        let result = motion.match(zones, fallback: [])
                        XCTAssertEqual(result.map { zones[$0].id }, [String(down)])
                    }
                }
            }
        }
    }

    func testDisjointProfilesDoNotCreateAnExtraVoiceOrChangeEnsembleEvidence() throws {
        let motion = scene(1)
        let zones = try guides(motion)
        let sources = LocalSource.learn(zones)
        let normal = motion.locate(zones, fallback: [], sources: sources, lag: 0)
        let ensemble = motion.locate(zones, fallback: [], sources: sources, lag: 0, ensemble: .open)
        XCTAssertEqual(normal.zones, [1])
        XCTAssertEqual(ensemble.zones.count, 1)
        XCTAssertEqual(normal.evidence, ensemble.evidence)
    }

    func testOverlappingZonesAndUnlearnedFallbackRemainProtected() throws {
        let motion = scene(1)
        var pads = try guides(motion)
        pads[1].points = pads[0].points
        XCTAssertEqual(motion.match(pads, fallback: []), [0])
        pads = try guides(motion)
        var cold = pads[0]
        cold.id = "cold"
        cold.forgetGuide()
        XCTAssertEqual(motion.match(pads + [cold], fallback: [2]), [2])
        pads[1].cameraOnly = true
        XCTAssertEqual(motion.match(pads, fallback: [0]), [0])
    }

    func testOneDroppedFrameCannotLeaveStaleDirectionOnTheNextFastFrame() throws {
        var motion = scene(1)
        let a = frame(0, after: false, at: 1.0 / 30)
        let b = frame(0, after: true, at: 1.0 / 20)
        motion.advance(b, previous: a, exposure: 0)
        let pads = try guides(motion)
        let sources = LocalSource.learn(pads)
        let visual = motion.locate(pads, fallback: [], sources: sources, lag: 0)
        let original = motion.locate(pads, fallback: [], sources: sources, lag: 0, ensemble: .balanced)
        XCTAssertEqual(visual.zones, original.zones)
        motion.advance(frame(0, after: false, at: 2), previous: b, exposure: 0)
        XCTAssertEqual(motion.match(pads, fallback: [1]), [1])
    }
}
