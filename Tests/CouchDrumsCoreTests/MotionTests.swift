import XCTest

@testable import CouchDrumsCore

final class MotionTests: XCTestCase {
    let polygon = Zone(
        name: "L", instrument: .snare,
        points: [
            Point(0.1, 0.1), Point(0.9, 0.1), Point(0.9, 0.4), Point(0.4, 0.4), Point(0.4, 0.9), Point(0.1, 0.9),
        ])
    func testConcaveEdgesAndLayerOrder() {
        XCTAssertTrue(polygon.contains(Point(0.2, 0.8)))
        XCTAssertTrue(polygon.contains(Point(0.1, 0.1)))
        XCTAssertTrue(polygon.contains(Point(0.6, 0.4)))
        XCTAssertFalse(polygon.contains(Point(0.7, 0.7)))
        var overlay = polygon
        overlay.id = "top"
        overlay.points.reverse()
        XCTAssertEqual(Setup(name: "Test", zones: [polygon, overlay]).zone(at: Point(0.2, 0.2))?.id, "top")
        overlay.points.removeLast(4)
        XCTAssertFalse(overlay.contains(Point(0.1, 0.1)))
    }
    func testFeatureTranslationAndUnsupportedSurfaces() throws {
        var seed: UInt32 = 491
        let pixels = (0..<(64 * 64)).map { _ -> UInt8 in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return UInt8(seed >> 24)
        }
        var moved = [UInt8](repeating: 0, count: pixels.count)
        let flat = GrayFrame(width: 64, height: 64, pixels: moved, time: 0)
        for y in 3..<64 { for x in 0..<60 { moved[(y - 3) * 64 + x + 4] = pixels[y * 64 + x] } }
        let frame = GrayFrame(width: 64, height: 64, pixels: pixels, time: 0)
        let next = GrayFrame(width: 64, height: 64, pixels: moved, time: 0.1)
        let anchor = FeatureAnchor(frame, zone: polygon)
        let offset = try XCTUnwrap(anchor.translation(in: next))
        XCTAssertEqual(offset.x, 4.0 / 64, accuracy: 0.0001)
        XCTAssertEqual(offset.y, -3.0 / 64, accuracy: 0.0001)
        XCTAssertNil(FeatureAnchor(flat, zone: polygon).translation(in: next))
        XCTAssertNil(anchor.translation(in: flat))
        let tracker = MotionTracker(Setup(name: "Test", zones: [polygon]))
        _ = tracker.process(frame)
        for _ in 0..<15 { _ = tracker.process(next) }
        XCTAssertEqual(tracker.zones[0].points[0], polygon.points[0] + offset)
    }
    func testPredictionBoundAndClapMedian() throws {
        var trajectory = Trajectory()
        trajectory.update(Point(0.3, 0.4), at: 0)
        trajectory.update(Point(0.3, 0.45), at: 0.016)
        XCTAssertGreaterThan(try XCTUnwrap(trajectory.predicted(after: 0.02)).y, 0.45)
        XCTAssertLessThanOrEqual(try XCTUnwrap(trajectory.predicted(after: 2)).y, 0.54)
        trajectory.update(Point(0.9, 0.9), at: 0.8)
        XCTAssertEqual(trajectory.predicted(after: 0.02), Point(0.9, 0.9))
        var claps = ClapCalibration()
        for t in [-0.1, 0.03, 0.047, 0.45, 0.81] { claps.add(audio: 0, visualArrival: t) }
        XCTAssertEqual(claps.count, 3)
        XCTAssertEqual(claps.estimate, 0.047)
    }
    func testCameraOnlyNoStationaryRepeats() {
        let tracker = MotionTracker(Setup(name: "Test", zones: [polygon]))
        var pixels = [UInt8](repeating: 20, count: 4096)
        func frame(_ t: Double) -> GrayFrame { GrayFrame(width: 64, height: 64, pixels: pixels, time: t) }
        XCTAssertTrue(tracker.process(frame(0)).strikes.isEmpty)
        for y in 10..<22 { for x in 10..<22 { pixels[y * 64 + x] = 222 } }
        XCTAssertEqual(tracker.process(frame(0.02)).strikes.first?.zone, 0)
        XCTAssertTrue(tracker.process(frame(0.5)).strikes.isEmpty)
    }
}

extension MotionTests {
    func testExposureStepIsNotAHit() {
        let tracker = MotionTracker(.desk)
        func frame(_ value: UInt8, _ time: Double) -> GrayFrame {
            GrayFrame(width: 160, height: 90, pixels: .init(repeating: value, count: 14400), time: time)
        }
        _ = tracker.process(frame(70, 0))
        let result = tracker.process(frame(138, 0.016))
        XCTAssertEqual(result.energy, 0)
        XCTAssertTrue(result.strikes.isEmpty)
    }
}
