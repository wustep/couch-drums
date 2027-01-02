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

    /// However long it takes, and nobody puts a camera back exactly where it was.
    func testTheNoticeStaysUntilTheCameraIsPutBack() {
        let tracker = MotionTracker(Setup(name: "Table", zones: pads))
        var time = 0.0
        func play(_ seconds: Double, dx: Int) {
            for _ in 0..<Int(seconds * 30) {
                time += 1.0 / 30
                _ = tracker.process(picture(time, dx: dx))
            }
        }
        play(4, dx: 0)
        play(40, dx: 110)
        XCTAssertTrue(tracker.cameraGone)
        // A second, smaller knock doesn't make the outlines right.
        play(5, dx: 134)
        XCTAssertTrue(tracker.cameraGone)
        XCTAssertEqual(tracker.seen, tracker.zones)
        play(6, dx: 12)
        XCTAssertFalse(tracker.cameraGone)
        XCTAssertEqual(shift(tracker).0, 12, accuracy: 1.5)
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

    func testACoveredLensIsNotAKnock() {
        let tracker = MotionTracker(Setup(name: "Table", zones: pads))
        for i in 0..<750 {
            let time = Double(i) / 30
            var frame = picture(time)
            if (4.0..<20).contains(time) {
                frame = GrayFrame(width: w, height: h, pixels: frame.pixels.map { 4 + $0 % 3 }, time: time)
            }
            _ = tracker.process(frame)
            XCTAssertFalse(tracker.cameraGone)
            XCTAssertEqual(tracker.seen, tracker.zones)
        }
    }

    /// Nothing stays put while someone aims the camera.
    func testItLearnsTheRoomAfterALongTimeAiming() {
        let tracker = MotionTracker(Setup(name: "Table", zones: pads))
        var settled = 0.0
        for i in 0..<1_050 {
            let time = Double(i) / 30
            let aim = time < 12 ? Int(25 * (time - 12)) : 0
            _ = tracker.process(picture(time, dx: time < 32 ? aim : 24))
            if i == 959 { settled = shift(tracker).0 }
        }
        XCTAssertEqual(shift(tracker).0 - settled, 24, accuracy: 1.5)
    }

    func testGoingLiveAgainKeepsTheView() {
        let setup = Setup(name: "Table", zones: pads)
        let analyzer = LiveAnalyzer(setup)
        var time = 0.0
        func play(_ seconds: Double, dx: Int) -> Double {
            var last = [Zone]()
            for _ in 0..<Int(seconds * 30) {
                time += 1.0 / 30
                last = analyzer.analyze(picture(time, dx: dx), arrival: time).2
            }
            return (last[0].center.x - pads[0].center.x) * Double(w)
        }
        _ = play(4, dx: 0)
        XCTAssertEqual(play(2.5, dx: 24), 24, accuracy: 1.5)
        _ = analyzer.reset(setup, keepingView: true)
        time += 60
        XCTAssertEqual(play(0.1, dx: 24), 24, accuracy: 1.5)
        // Put back during the break.
        _ = analyzer.reset(setup, keepingView: true)
        time += 60
        XCTAssertEqual(play(2.5, dx: 0), 0, accuracy: 1.5)
    }

    func testTurningTheCameraStartsOver() {
        let tracker = MotionTracker(Setup(name: "Table", zones: pads))
        for i in 0..<195 { _ = tracker.process(picture(Double(i) / 30, dx: i < 120 ? 0 : 24)) }
        XCTAssertEqual(shift(tracker).0, 24, accuracy: 1.5)
        let turned = GrayFrame(width: h, height: w, pixels: picture(7).pixels, time: 7)
        _ = tracker.process(turned)
        XCTAssertEqual(tracker.seen, tracker.zones)
    }

    /// A pad near the edge can leave the picture. Opening Outlines then must not flatten it.
    func testAPadAtTheEdgeKeepsItsShape() {
        let pad = Zone(id: "C", name: "Hi-hat", instrument: .hiHat, points: [
            Point(0.4, 0.03), Point(0.6, 0.03), Point(0.6, 0.11), Point(0.4, 0.11),
        ])
        let home = pads + [pad]
        let up = Point(0.05, -0.18)
        let settled = home.settled(at: home.map { zone in
            var zone = zone
            zone.points = zone.points.map { ($0 + up).clipped }
            return zone
        })
        for (point, old) in zip(settled[0].points, home[0].points) {
            XCTAssertEqual(point.x, old.x + up.x, accuracy: 1e-9)
            XCTAssertEqual(point.y, old.y + up.y, accuracy: 1e-9)
        }
        let ys = settled[2].points.map(\.y)
        XCTAssertEqual(ys.min()!, 0, accuracy: 1e-9)
        XCTAssertEqual(ys.max()!, 0.08, accuracy: 1e-9)
        XCTAssertEqual(settled[2].points[0].x, 0.45, accuracy: 1e-9)
    }

    func testMovingAllPadsTakesWhatTheyLearnedAlong() throws {
        var example = [Float](repeating: 0, count: SceneMotion.width)
        example[10 * SceneMotion.columns + 20] = 1
        var home = pads
        home[0].visual = try XCTUnwrap(VisualProfile(examples: [example]))
        let shift = Point(2.0 / 40, 1.0 / 24)
        let moved = home.shifted(by: shift)
        for (new, old) in zip(moved.flatMap(\.points), home.flatMap(\.points)) {
            XCTAssertEqual(new.x, old.x + shift.x, accuracy: 1e-9)
            XCTAssertEqual(new.y, old.y + shift.y, accuracy: 1e-9)
        }
        XCTAssertEqual(try XCTUnwrap(moved[0].visual).template[11 * SceneMotion.columns + 22], 1, accuracy: 0.001)
        // While a finger moves, only the outlines follow.
        let dragging = home.shifted(by: shift, learned: false)
        XCTAssertEqual(dragging.map(\.points), moved.map(\.points))
        XCTAssertEqual(dragging[0].visual, home[0].visual)
        XCTAssertEqual(home.shifted(by: Point(0.05 - 0.9 + 0.85, 0)), home)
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
        for (point, place) in zip(settled.flatMap(\.points), seen.flatMap(\.points)) {
            XCTAssertEqual(point.x, place.x, accuracy: 1e-9)
            XCTAssertEqual(point.y, place.y, accuracy: 1e-9)
        }
        XCTAssertEqual(try XCTUnwrap(settled[0].visual).template[9 * columns + 22], 0.6, accuracy: 0.001)
        XCTAssertNil(settled[1].visual)
        XCTAssertEqual(pads.settled(at: pads), pads)
    }
}
