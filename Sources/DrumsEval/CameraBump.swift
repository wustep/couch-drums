#if CURRENT_REPLAY
import CouchDrumsCore
import Foundation

/// A pretend knock to the camera. From one moment on, every picture is moved by whole
/// pixels and the uncovered edge repeats its last row or column. A real knock also turns,
/// blurs and uncovers new scenery, so this is the easy case.
struct CameraBump {
    let dx, dy: Int
    static func requested() throws -> CameraBump? {
        guard let bumpRequest else { return nil }
        let parts = bumpRequest.dropFirst("--bump=".count).split(separator: ",").map { Int($0) }
        guard parts.count == 2, let dx = parts[0], let dy = parts[1], abs(dx) <= 160, abs(dy) <= 90 else {
            throw BenchError.invalid
        }
        return CameraBump(dx: dx, dy: dy)
    }
    func moved(_ frame: GrayFrame) -> GrayFrame {
        let w = frame.width, h = frame.height
        var out = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let row = min(h - 1, max(0, y - dy)) * w
            for x in 0..<w { out[y * w + x] = frame.pixels[row + min(w - 1, max(0, x - dx))] }
        }
        return GrayFrame(width: w, height: h, pixels: out, time: frame.time)
    }
    func moved(_ pads: [Zone], width: Int, height: Int) -> [Zone] {
        pads.map { pad in
            var pad = pad
            pad.points = pad.points.map {
                Point(min(1, max(0, $0.x + Double(dx) / Double(width))), min(1, max(0, $0.y + Double(dy) / Double(height))))
            }
            return pad
        }
    }
    func applied(to input: Replay, from cut: Double) throws -> Replay {
        var frames = Data(capacity: input.frames.count)
        for i in input.session.frameTimes.indices {
            let frame = input.frame(i)
            frames.append(contentsOf: frame.time < cut ? frame.pixels : moved(frame).pixels)
        }
        return try Replay(session: input.session, frames: frames, mic: input.mic)
    }
}

/// The same question for any film: does the app think the camera moved, and when?
func filmShifts(_ path: String) throws {
    let w = 320, h = 180, fps = 30.0
    let data = try ffmpeg(path, ["-an", "-vf", "scale=\(w):\(h):flags=area,fps=30", "-pix_fmt", "gray", "-f", "rawvideo"])
    let tracker = MotionTracker(.desk)
    var moves = [String](), last = Point(0, 0), gone = false
    for i in 0..<(data.count / (w * h)) {
        let pixels = Array(data[(data.startIndex + i * w * h)..<(data.startIndex + (i + 1) * w * h)])
        _ = tracker.process(GrayFrame(width: w, height: h, pixels: pixels, time: Double(i) / fps))
        if tracker.cameraGone != gone {
            gone.toggle()
            moves.append(String(format: "%.1fs %@", Double(i) / fps, gone ? "GONE" : "back"))
        }
        // The pads start inside the picture, so some corner shows the shift unclipped.
        let d = tracker.seen[0].center - tracker.zones[0].center
        if (d - last).length > 0.001 {
            moves.append(String(format: "%.1fs %+.0f,%+.0f", Double(i) / fps, d.x * Double(w), d.y * Double(h)))
            last = d
        }
    }
    print(URL(fileURLWithPath: path).lastPathComponent, String(format: "%.0fs", Double(data.count / (w * h)) / fps),
          moves.isEmpty ? "still" : moves.joined(separator: " | "))
}

/// Where the outlines sit while nothing moves, and after a pretend knock.
func outlineReplay(at folder: URL) throws {
    let scene = try JSONDecoder().decode(
        LimbScene.self, from: Data(contentsOf: folder.appendingPathComponent("scene.json")))
    var input = try scene.decode(at: folder)
    let bump = try CameraBump.requested()
    if let bump { input = try bump.applied(to: input, from: scene.cut) }
    if fixedOutlines { input.session.setup.anchor = false }
    let home = input.session.setup.zones
    let tracker = MotionTracker(input.session.setup)
    let w = Double(scene.width), h = Double(scene.height)
    var still = (count: 0, moved: 0, worst: 0.0)
    var after = (count: 0, right: 0, worst: 0.0)
    var found: Double?, gone: Double?, goneStill = 0
    var costs = [Double]()
    for i in input.session.frameTimes.indices {
        let frame = input.frame(i)
        let start = DispatchTime.now().uptimeNanoseconds
        _ = tracker.process(frame)
        costs.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
        let shaken = bump != nil && frame.time >= scene.cut
        if tracker.cameraGone {
            if shaken { gone = gone ?? frame.time - scene.cut } else { goneStill += 1 }
        }
        var right = true
        for (pad, old) in zip(tracker.seen, home) {
            let wanted = shaken ? Point(Double(bump!.dx), Double(bump!.dy)) : Point(0, 0)
            var error = 0.0
            for (new, old) in zip(pad.points, old.points) {
                // A corner clipped at the picture's edge can't show the full shift.
                guard new.x > 0, new.x < 1, new.y > 0, new.y < 1 else { continue }
                let x = (new.x - old.x) * w - wanted.x
                let y = (new.y - old.y) * h - wanted.y
                error = max(error, hypot(x, y))
            }
            if shaken {
                after.count += 1
                after.right += error <= 1.5 ? 1 : 0
                after.worst = max(after.worst, error)
                right = right && error <= 1.5
            } else {
                still.count += 1
                still.moved += error > 0.5 ? 1 : 0
                still.worst = max(still.worst, error)
            }
        }
        if shaken, right, found == nil { found = frame.time - scene.cut }
    }
    costs.sort()
    var result: [String: Any] = [
        "scene": scene.name, "still": still.count, "still_moved": still.moved, "still_worst_px": still.worst, "gone_still": goneStill,
        "p50_ms": costs[costs.count / 2], "p99_ms": costs[costs.count * 99 / 100], "max_ms": costs.last ?? 0,
    ]
    if bump != nil {
        result["after"] = after.count
        result["after_right"] = after.right
        result["after_worst_px"] = after.worst
        if let found { result["found_s"] = found }
        if let gone { result["gone_s"] = gone }
    }
    print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: .sortedKeys), as: UTF8.self))
}
#endif
