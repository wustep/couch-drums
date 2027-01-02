import XCTest

@testable import CouchDrumsCore

/// A room with detail around a bare table, drawn at any camera position.
final class CameraShiftTests: XCTestCase {
    private let w = 320, h = 180
    private let pads = ["L", "R"].enumerated().map { i, name in
        let x = 0.3 + 0.22 * Double(i)
        return Zone(id: name, name: name, instrument: .snare, points: [
            Point(x, 0.6), Point(x + 0.18, 0.6), Point(x + 0.18, 0.85), Point(x, 0.85),
        ])
    }
    private func picture(_ time: Double, dx: Int = 0, dy: Int = 0, arm: Int? = nil, room: Bool = true) -> GrayFrame {
        func square(_ x: Int, _ y: Int) -> UInt8 {
            // Blocks of different brightness, the same wherever the camera points.
            let a = UInt32(truncatingIfNeeded: (x + 400) / 12), b = UInt32(truncatingIfNeeded: (y + 400) / 9)
            return UInt8(60 + ((a &* 7919) ^ (b &* 104_729)) % 120)
        }
        var pixels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let sx = x - dx, sy = y - dy
                let table = (70..<250).contains(sx) && sy > 90
                var value = room && !table ? square(sx, sy) : 150
                if let arm, abs(x - arm) < 34, y > 30 { value = 90 }
                pixels[y * w + x] = value &+ UInt8((x &* 31 &+ y &* 17 &+ Int(time * 60) &* 13) % 3)
            }
        }
        return GrayFrame(width: w, height: h, pixels: pixels, time: time)
    }
    private func shift(_ tracker: MotionTracker) -> (Double, Double) {
        let d = tracker.seen[0].center - tracker.zones[0].center
        return (d.x * Double(w), d.y * Double(h))
    }

    func testOutlinesFollowAKnockedCameraOnABareTable() {
        let tracker = MotionTracker(Setup(name: "Table", zones: pads))
        var time = 0.0
        func play(_ seconds: Double, dx: Int = 0, dy: Int = 0) {
            for _ in 0..<Int(seconds * 30) {
                time += 1.0 / 30
                _ = tracker.process(picture(time, dx: dx, dy: dy, arm: 160 + Int(60 * sin(time * 5))))
            }
        }
        play(4)
        XCTAssertEqual(tracker.seen, tracker.zones)
        play(2.5, dx: 26, dy: -14)
        XCTAssertEqual(shift(tracker).0, 26, accuracy: 1.5)
        XCTAssertEqual(shift(tracker).1, -14, accuracy: 1.5)
        // What the pads learned belongs to the first view, so the outlines inside stay there.
        XCTAssertEqual(tracker.zones, pads)
        // A second knock is measured from home, not from the first.
        play(2.5, dx: -20, dy: 6)
        XCTAssertEqual(shift(tracker).0, -20, accuracy: 1.5)
        XCTAssertEqual(shift(tracker).1, 6, accuracy: 1.5)
        play(2.5)
        XCTAssertEqual(shift(tracker).0, 0, accuracy: 1.5)
        XCTAssertEqual(shift(tracker).1, 0, accuracy: 1.5)
    }

    func testAMovingPlayerDoesNotMoveTheOutlines() {
        // With and without anything steady to hold on to.
        for room in [true, false] {
            let tracker = MotionTracker(Setup(name: "Table", zones: pads))
            for i in 0..<300 {
                let time = Double(i) / 30
                _ = tracker.process(picture(time, arm: 60 + i * 2 / 3, room: room))
                XCTAssertEqual(tracker.seen, tracker.zones)
            }
        }
    }

    func testAKnockTooBigToFollowIsReported() {
        let analyzer = LiveAnalyzer(Setup(name: "Table", zones: pads))
        var time = 0.0
        func play(_ seconds: Double, dx: Int) -> (Bool, [Zone]) {
            var last = (false, [Zone]())
            for _ in 0..<Int(seconds * 30) {
                time += 1.0 / 30
                let (_, motion, zones) = analyzer.analyze(picture(time, dx: dx), arrival: time)
                last = (motion.cameraGone, zones)
            }
            return last
        }
        XCTAssertFalse(play(4, dx: 0).0)
        let gone = play(5, dx: 110)
        XCTAssertTrue(gone.0)
        XCTAssertEqual(gone.1, pads)
        // Put back, the outlines fit again and there is nothing to report.
        XCTAssertFalse(play(2, dx: 0).0)
        // Outlines drawn again start over.
        XCTAssertTrue(play(5, dx: 110).0)
        _ = analyzer.reset(Setup(name: "Table", zones: pads))
        XCTAssertFalse(play(4, dx: 110).0)
    }

    /// Someone who sat in view while the app learned the room gets up and leaves.
    func testARoomThatChangesIsLearnedAgain() {
        let tracker = MotionTracker(Setup(name: "Table", zones: pads))
        var time = 0.0
        func play(_ seconds: Double, dx: Int = 0, guest: Bool) {
            for _ in 0..<Int(seconds * 30) {
                time += 1.0 / 30
                let frame = picture(time, dx: dx)
                var pixels = frame.pixels
                // A patterned shirt across most of the picture, moved along with the view.
                if guest {
                    for y in 0..<h where y < 150 {
                        for x in max(0, 20 + dx)..<min(w, 270 + dx) {
                            pixels[y * w + x] = UInt8(40 + ((x - dx) / 11 * 37 + y / 10 * 59) % 150)
                        }
                    }
                }
                _ = tracker.process(GrayFrame(width: w, height: h, pixels: pixels, time: time))
            }
        }
        play(12, guest: true)
        play(13, guest: false)
        XCTAssertEqual(tracker.seen, tracker.zones)
        XCTAssertFalse(tracker.cameraGone)
        play(2, dx: 24, guest: false)
        XCTAssertEqual(shift(tracker).0, 24, accuracy: 1.5)
        XCTAssertEqual(shift(tracker).1, 0, accuracy: 1.5)
    }

    func testFollowingCanBeTurnedOff() {
        var setup = Setup(name: "Table", zones: pads)
        setup.anchor = false
        let tracker = MotionTracker(setup)
        for i in 0..<200 { _ = tracker.process(picture(Double(i) / 30, dx: i < 100 ? 0 : 30)) }
        XCTAssertEqual(tracker.seen, pads)
    }

    func testALearnedPadMovesWithItsOutline() throws {
        let columns = SceneMotion.columns, cells = SceneMotion.cells
        var example = [Float](repeating: 0, count: SceneMotion.width)
        example[10 * columns + 20] = 3
        example[8 * cells + 12 * columns + 22] = 4
        let learned = try XCTUnwrap(VisualProfile(examples: [example]))
        // Two cells right and one up.
        let moved = try XCTUnwrap(learned.moved(by: Point(2.0 / 40, -1.0 / 24)))
        XCTAssertEqual(moved.template[9 * columns + 22], 0.6, accuracy: 0.001)
        XCTAssertEqual(moved.template[8 * cells + 11 * columns + 24], 0.8, accuracy: 0.001)
        XCTAssertTrue(moved.valid)
        XCTAssertEqual(learned.moved(by: Point(0, 0)), learned)
        XCTAssertNil(learned.moved(by: Point(0.9, 0)))

        var pads = pads
        pads[0].visual = learned
        // The right edge cuts one corner short, and the full shift still counts.
        pads[1].points[1].x = 0.99
        var seen = pads
        for i in seen.indices {
            seen[i].points = seen[i].points.map { Point(min(1, $0.x + 2.0 / 40), $0.y - 1.0 / 24) }
        }
        let settled = pads.settled(at: seen)
        XCTAssertEqual(settled.map(\.points), seen.map(\.points))
        XCTAssertEqual(try XCTUnwrap(settled[0].visual).template[9 * columns + 22], 0.6, accuracy: 0.001)
        XCTAssertNil(settled[1].visual)
        XCTAssertEqual(pads.settled(at: pads), pads)
    }
}
