import CoreGraphics
import Foundation
import Vision

public struct GrayFrame {
    public let width, height: Int
    public let pixels: [UInt8]
    public let time: Double
    public init(width: Int, height: Int, pixels: [UInt8], time: Double) {
        precondition(width > 0 && height > 0 && pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
        self.time = time
    }
    public var image: CGImage? {
        guard let source = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: source,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// Sparse textured patches around (and just outside) a polygon. Translation
/// consensus ignores hands occluding the surface. Compare with the original
/// anchor, never integrate incremental shifts into a drifting polygon.
public struct FeatureAnchor {
    private let reference: GrayFrame
    private var features: [Int] = []
    public init(_ frame: GrayFrame, zone: Zone) {
        reference = frame
        let w = frame.width
        let h = frame.height
        let p = frame.pixels
        let xs = zone.points.map(\.x)
        let ys = zone.points.map(\.y)
        let x0 = max(3, Int((xs.min() ?? 0) * Double(w)) - 6)
        let x1 = min(w - 4, Int((xs.max() ?? 1) * Double(w)) + 6)
        let y0 = max(3, Int((ys.min() ?? 0) * Double(h)) - 6)
        let y1 = min(h - 4, Int((ys.max() ?? 1) * Double(h)) + 6)
        guard x0 < x1, y0 < y1 else { return }
        for y in stride(from: y0, through: y1, by: max(6, (y1 - y0 + 3) / 4)) {
            for x in stride(from: x0, through: x1, by: max(6, (x1 - x0 + 3) / 4)) {
                var best = 16
                var index = 0
                for dy in 0...min(4, y1 - y) {
                    for dx in 0...min(4, x1 - x) {
                        let i = (y + dy) * w + x + dx
                        let score = min(
                            abs(Int(p[i - 2]) - Int(p[i + 2])), abs(Int(p[i - 2 * w]) - Int(p[i + 2 * w])))
                        if score > best {
                            best = score
                            index = i
                        }
                    }
                }
                if index > 0 { features.append(index) }
            }
        }
    }

    public func translation(in frame: GrayFrame, radius: Int = 8) -> Point? {
        let w = reference.width
        let h = reference.height
        guard w == frame.width, h == frame.height, features.count >= 3 else { return nil }
        var votes: [Int: Int] = [:]
        let stride = 2 * radius + 1
        for i in features {
            var best = Int.max
            var second = Int.max
            var match = 0
            let x = i % w
            let y = i / w
            for dy in max(-radius, 2 - y)...min(radius, h - 3 - y) {
                for dx in max(-radius, 2 - x)...min(radius, w - 3 - x) {
                    let j = i + dy * w + dx
                    var cost = 0
                    for row in -2...2 {
                        let a = i + row * w
                        let b = j + row * w
                        for col in -2...2 {
                            cost += abs(Int(reference.pixels[a + col]) - Int(frame.pixels[b + col]))
                        }
                        if cost >= second { break }
                    }
                    if cost < best {
                        second = best
                        best = cost
                        match = (dy + radius) * stride + dx + radius
                    } else if cost < second {
                        second = cost
                    }
                }
            }
            if best < 25 * 18 && Double(best) < Double(second) * 0.87 { votes[match, default: 0] += 1 }
        }
        guard let (key, count) = votes.max(by: { $0.value < $1.value }),
            count >= max(3, features.count / 4), count * 2 > votes.values.reduce(0, +)
        else { return nil }
        return Point(Double(key % stride - radius) / Double(w), Double(key / stride - radius) / Double(h))
    }
}

/// Optional slow path. Sticks do not have hand landmarks, so the tracker
/// treats these points only as hints. Kept separate for controlled benchmarks.
public final class PoseTracker {
    private let request = VNDetectHumanHandPoseRequest()
    public init() { request.maximumHandCount = 2 }
    public func tips(in frame: GrayFrame) throws -> [Point] {
        guard let image = frame.image else { return [] }
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { hand in
            guard let tip = try? hand.recognizedPoint(.indexTip), tip.confidence > 0.3 else { return nil }
            return Point(tip.location.x, 1 - tip.location.y)
        }
    }
}

public struct MotionResult {
    public var focus: [Int]
    public var strikes: [(zone: Int, velocity: Int)]
    public var energy: Double
    public var contact: Point?
}

private struct Mask {
    var indices = [Int]()
    init(_ zone: Zone, _ w: Int, _ h: Int) {
        let minX = max(0, Int((zone.points.map(\.x).min() ?? 0) * Double(w)))
        let maxX = min(w, Int(ceil((zone.points.map(\.x).max() ?? 1) * Double(w))))
        let minY = max(0, Int((zone.points.map(\.y).min() ?? 0) * Double(h)))
        let maxY = min(h, Int(ceil((zone.points.map(\.y).max() ?? 1) * Double(h))))
        guard minX < maxX, minY < maxY else { return }
        for y in minY..<maxY {
            for x in minX..<maxX
            where zone.contains(Point((Double(x) + 0.5) / Double(w), (Double(y) + 0.5) / Double(h))) {
                indices.append(y * w + x)
            }
        }
    }
}

public struct Trajectory {
    public private(set) var point: Point?
    private var velocity = Point(0, 0)
    private var last = -1.0
    public init() {}
    public mutating func update(_ position: Point, at time: Double) {
        let dt = time - last
        if let p = point, dt > 0.001, dt < 0.1 {
            velocity = velocity * 0.28 + (position - p) * (0.72 / dt)
        } else {
            velocity = Point(0, 0)
        }
        point = position
        last = time
    }
    public func predicted(after delay: Double) -> Point? {
        guard let point else { return nil }
        let horizon = min(0.09, max(0, delay))
        return (point + velocity * min(horizon, 0.09 / max(velocity.length, 0.001))).clipped
    }
}

private struct Track {
    var trajectory = Trajectory()
    var energy = 0.0, floor = 0.0, lastStrike = -1.0
    var armed = true
}

/// Luma motion, local noise floors and one short trajectory per polygon.
/// Call on a serial video queue. No image processing runs on an audio callback.
public final class MotionTracker {
    public private(set) var zones: [Zone]
    private let original: [Zone]
    private var previous: GrayFrame?
    private var anchors = [FeatureAnchor]()
    private var masks = [Mask]()
    private var tracks: [Track]
    private var count = 0
    public var anchoring: Bool
    public var predict = true
    public init(_ setup: Setup) {
        original = setup.zones
        zones = setup.zones
        tracks = Array(repeating: Track(), count: zones.count)
        anchoring = setup.anchor
    }
    public func process(_ frame: GrayFrame, lag: Double = 0, pose: [Point] = []) -> MotionResult {
        let w = frame.width
        let h = frame.height
        defer {
            previous = frame
            count += 1
        }
        guard let prev = previous, prev.width == w, prev.height == h else {
            masks = zones.map { Mask($0, w, h) }
            if anchoring { anchors = original.map { FeatureAnchor(frame, zone: $0) } }
            return MotionResult(focus: [], strikes: [], energy: 0, contact: nil)
        }
        if anchoring && count % 15 == 0 {
            for (i, anchor) in anchors.enumerated() {
                if let d = anchor.translation(in: frame),
                    (zones[i].center - original[i].center - d).length > 0.001
                {
                    zones[i].points = original[i].points.map { ($0 + d).clipped }
                    masks[i] = Mask(zones[i], w, h)
                }
            }
        }
        // A lighting or auto-exposure step changes the whole frame at once.
        // Estimate its signed offset from a sparse grid before testing motion.
        var changes: [Int] = []
        for y in 0..<5 {
            for x in 0..<5 {
                let k = ((2 * y + 1) * h / 10) * w + (2 * x + 1) * w / 10
                changes.append(Int(frame.pixels[k]) - Int(prev.pixels[k]))
            }
        }
        let shift = changes.sorted()[12]
        let exposure = abs(shift) >= 5 ? shift : 0
        var scores = [Double](repeating: 0, count: zones.count)
        var energy = 0.0
        var strikes: [(Int, Int)] = []
        for i in zones.indices {
            var sum = 0
            var sx = 0
            var sy = 0
            for index in masks[i].indices {
                let delta = abs(Int(frame.pixels[index]) - Int(prev.pixels[index]) - exposure)
                let weight = max(0, delta - 9)
                sx += (index % w) * weight
                sy += (index / w) * weight
                sum += weight
            }
            let value = Double(sum) / Double(max(1, masks[i].indices.count))
            energy = max(energy, value)
            var track = tracks[i]
            let rising = value > max(1.4, track.floor * 1.7) && value > track.energy * 1.09
            if value > 0.2 {
                track.trajectory.update(
                    Point(Double(sx) / Double(sum * w), Double(sy) / Double(sum * h)), at: frame.time)
            }
            let lead = predict ? min(2.5, lag / max(0.008, frame.time - prev.time)) : 0
            let forecast = max(value * 0.3, value + lead * (value - track.energy) * 0.3)
            // Small dark foot targets often have less contrast than a stick on cloth.
            let strength = forecast / (1 + track.floor * 0.65) * (zones[i].instrument.isKick ? 1.55 : 1)
            scores[i] += strength
            if predict, let projected = track.trajectory.predicted(after: lag), value > 0.2 {
                if zones[i].contains(projected) {
                    scores[i] += strength * 0.25
                } else if let j = zones.lastIndex(where: { $0.contains(projected) }) {
                    scores[j] += strength * 0.65
                }
            }
            if pose.contains(where: zones[i].contains) { scores[i] *= 1.7 }
            if value < max(0.85, track.floor * 0.85) { track.armed = true }
            if rising && track.armed && frame.time - track.lastStrike > 0.062 {
                strikes.append((i, max(1, zones[i].calibration.velocity(Float(value / 42)))))
                track.armed = false
                track.lastStrike = frame.time
            }
            track.floor += 0.065 * (value - track.floor)
            track.energy = value
            tracks[i] = track
        }
        let ranked = zones.indices.filter { !zones[$0].cameraOnly }.sorted { scores[$0] > scores[$1] }
        var focus = [Int]()
        if let first = ranked.first {
            focus.append(first)
            if scores[first] > 1.3,
                let second = ranked.dropFirst().first(where: {
                    zones[$0].instrument.isKick != zones[first].instrument.isKick
                        && scores[$0] > max(0.95, scores[first] * 0.54)
                })
            {
                focus.append(second)
            }
        }
        return MotionResult(
            focus: focus, strikes: strikes, energy: energy,
            contact: focus.first.flatMap { tracks[$0].trajectory.predicted(after: lag) })
    }
}

public struct ClapCalibration {
    private var offsets: [Double] = []
    public init() {}
    public mutating func add(audio: Double, visualArrival: Double) {
        let delay = visualArrival - audio
        if (0...0.5).contains(delay) { offsets.append(delay) }
    }
    public var count: Int { offsets.count }
    public var estimate: Double? { offsets.isEmpty ? nil : offsets.sorted()[offsets.count / 2] }
}
