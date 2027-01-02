import CoreGraphics
import Foundation
import Vision

public struct GrayFrame {
    public let width, height: Int
    public let pixels: [UInt8]
    public let time: Double
    /// A substituted arrival time remains usable by the tracker, but cannot measure frame age.
    public let hasCaptureTime: Bool
    public init(width: Int, height: Int, pixels: [UInt8], time: Double, hasCaptureTime: Bool = true) {
        precondition(width > 0 && height > 0 && pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
        self.time = time
        self.hasCaptureTime = hasCaptureTime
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

    func fits(_ frame: GrayFrame) -> Bool { reference.width == frame.width && reference.height == frame.height }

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
    public var scene: Focus
    public var strikes: [(zone: Int, velocity: Int)]
    public var energy: Double
    public var contact: Point?
    /// A fresh increase in movement inside a microphone pad. It may
    /// corroborate a soft sound, but can never create a mic onset.
    public internal(set) var approach = false
    /// Stronger polygon on a two-pad mic setup, before any guide or
    /// trajectory score. A tied frame has no side.
    public internal(set) var pairSide: Int?
    /// The camera moved too far to follow, so the outlines are probably off their pads.
    public internal(set) var cameraGone = false
}

private struct Mask {
    var span = 0, midX = 0, midY = 0
    var indices = [Int]()
    init(_ zone: Zone, _ w: Int, _ h: Int) {
        let minX = max(0, Int((zone.points.map(\.x).min() ?? 0) * Double(w)))
        let maxX = min(w, Int(ceil((zone.points.map(\.x).max() ?? 1) * Double(w))))
        let minY = max(0, Int((zone.points.map(\.y).min() ?? 0) * Double(h)))
        let maxY = min(h, Int(ceil((zone.points.map(\.y).max() ?? 1) * Double(h))))
        guard minX < maxX, minY < maxY else { return }
        span = maxX - minX
        midX = (maxX + minX) / 2
        midY = (maxY + minY) / 2
        for y in minY..<maxY {
            for x in minX..<maxX
            where zone.contains(Point((Double(x) + 0.5) / Double(w), (Double(y) + 0.5) / Double(h))) {
                indices.append(y * w + x)
            }
        }
    }
}

private struct RegionalMotion {
    let energy, direction: Double
    let cells: SIMD8<Double>
    let center: Point
    let left, right, top, bottom: Int
    let entering: Bool
}

/// Combine fragments of a single vertical stroke across polygon edges.
/// Two compact, well-separated strokes can play together regardless of the
/// microphone spectrum. Crowded frames use regional motion.
private struct Stroke {
    var zone: Int
    var box: CGRect
    var strength: Double
    var localized: Bool

    static func contacts(_ points: [Stroke]) -> [Int] {
        var groups: [Stroke] = []
        for point in points.sorted(by: { $0.box.maxY > $1.box.maxY }) {
            guard point.box.width < 1.0 / 6, point.box.height < 1.0 / 3 else { return [] }
            if let j = groups.indices.first(where: {
                let combined = groups[$0].box.union(point.box)
                return combined.width < 1.0 / 6 && combined.height < 1.0 / 3
            }) {
                groups[j].box = groups[j].box.union(point.box)
            } else {
                if groups.count == 2 { return [] }
                groups.append(point)
            }
        }
        if groups.count == 2 {
            let a = groups[0].box
            let b = groups[1].box
            // A moving edge spanning a whole pad can be a passing arm.
            // Require space to distinguish two independent contact tips.
            guard groups[0].localized && groups[1].localized,
                min(groups[0].strength, groups[1].strength) > 0.55,
                hypot(a.midX - b.midX, a.midY - b.midY) > 0.23
            else { return [] }
        }
        return groups.map(\.zone)
    }
}

extension Mask {
    /// Contrast-weighted vertical flow across a pad, positive downward.
    /// Normalize by both the changing pixels and the whole patch so a
    /// handful of noisy edges in an otherwise still pad cannot dominate.
    func strokeDirection(_ now: GrayFrame, from old: GrayFrame, exposure: Int) -> Float? {
        let w = now.width
        let count = now.pixels.count
        var mass = 0, edges = 0
        var vertical: Float = 0
        for i in indices {
            let delta = Int(now.pixels[i]) - Int(old.pixels[i]) - exposure
            let weight = abs(delta) - 9
            guard weight > 0 else { continue }
            mass += weight
            guard i >= w, i < count - w, i % w > 0, i % w < w - 1 else { continue }
            edges += 1
            let gx = Float(Int(now.pixels[i + 1]) + Int(old.pixels[i + 1])
                - Int(now.pixels[i - 1]) - Int(old.pixels[i - 1])) * 0.25
            let gy = Float(Int(now.pixels[i + w]) + Int(old.pixels[i + w])
                - Int(now.pixels[i - w]) - Int(old.pixels[i - w])) * 0.25
            let d = Float(delta)
            vertical += -2 * d * Float(weight) * gy / (gx * gx + gy * gy + d * d + 12)
        }
        guard edges > 1, mass * 10 > indices.count else { return nil }
        return vertical / (Float(mass) + 0.1 * Float(indices.count))
    }

    func measure(_ frame: GrayFrame, _ prev: GrayFrame, _ background: [UInt8], _ exposure: Int, spatial: Bool)
        -> RegionalMotion
    {
        let w = frame.width
        let h = frame.height
        var sum = 0
        var retreat = 0
        var sx = 0
        var sy = 0
        var flow = 0.0
        var cells = SIMD8<Double>.zero
        var x0 = w
        var x1 = -1
        var y0 = h
        var y1 = -1
        for index in indices {
            let change = Int(frame.pixels[index]) - Int(prev.pixels[index]) - exposure
            let weight = abs(change) - 9
            guard weight > 0 else { continue }
            // Pixels returning to their resting tone are a retreating
            // limb. Exclude a fully vacated region from tip competition.
            if abs(Int(frame.pixels[index]) - Int(background[index])) < 10 { retreat += weight }
            x0 = min(x0, index % w)
            x1 = max(x1, index % w)
            y0 = min(y0, index / w)
            y1 = index / w
            sx += (index % w) * weight
            sy += (index / w) * weight
            sum += weight
            // Signed vertical normal flow. The symmetric spatial gradient
            // cancels edge polarity and the denominator bounds outliers.
            if index >= w, index < frame.pixels.count - w {
                let up = Int(frame.pixels[index - w]) + Int(prev.pixels[index - w])
                let down = Int(frame.pixels[index + w]) + Int(prev.pixels[index + w])
                let dy = Double(down - up) * 0.25
                let t = Double(change)
                let vertical = Double(weight) * min(1, max(-1, -dy * t / (0.3 * (dy * dy + t * t))))
                flow += vertical
                if spatial {
                    let cell = (index % w < midX ? 0 : 1) + (index / w < midY ? 0 : 2)
                    cells[cell] += Double(weight)
                    cells[cell + 4] += vertical
                }
            }
        }
        let value = Double(sum) / Double(max(1, indices.count))
        let direction = flow / Double(max(1, sum))
        let center = Point(Double(sx) / Double(max(1, sum * w)), Double(sy) / Double(max(1, sum * h)))
        return RegionalMotion(
            energy: value, direction: direction, cells: cells / Double(max(1, indices.count)), center: center,
            left: x0, right: x1, top: y0, bottom: y1, entering: value > 0.07 && retreat * 10 < sum * 9)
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
    var recent = 0.0
    var lift = 0.0
    var approach = 0.0
    var front = -1
    var previousEnergy = 0.0
    var previousDirection = 0.0
    var contact = 0.0, lastContact = 0.0
}

/// Luma motion, local noise floors and one short trajectory per polygon.
/// Call on a serial video queue. No image processing runs on an audio callback.
public final class MotionTracker {
    /// The outlines as drawn. The picture is straightened to fit them, not the other way
    /// around, because a learned pad is a place in the whole picture.
    public let zones: [Zone]
    /// The outlines where the camera sees them now.
    public var seen: [Zone] {
        guard let size = previous, camera.x != 0 || camera.y != 0 else { return zones }
        let d = Point(Double(camera.x) / Double(size.width), Double(camera.y) / Double(size.height))
        return zones.map { zone in
            var zone = zone
            zone.points = zone.points.map { ($0 + d).clipped }
            return zone
        }
    }
    private var camera = CameraShift()
    private var unaltered: GrayFrame?
    public var cameraGone: Bool { anchoring && camera.gone }
    private let trackPair: Bool
    private var earlier: GrayFrame?
    private var previous: GrayFrame?
    private var background: [UInt8] = []
    private var anchors = [FeatureAnchor]()
    private var masks = [Mask]()
    private var tracks: [Track]
    private var count = 0
    private var lastHand = -1.0
    private let mixedTriggers: Bool
    private typealias Candidate = (index: Int, value: Double, direction: Double, edge: Int)
    public var anchoring: Bool
    public var model = VisionModel.selected
    public var predict = true
    /// Export the same camera features used at inference. No audio, labels,
    /// coordinates, template names or zone identifiers enter a feature vector.
    public private(set) var descriptors = [[Double]]()
    private var forest = ContactForest()
    private var history = VisualHistory()
    private var limbs = LimbTracker()
    private var sparse = SparseApproach()
    private var motionMap = SceneMotion()
    private let sources: [LocalSource]
    private let ensemble: ChordResponse?
    func guideObservation(lag: Double) -> SceneMotion.Observation? {
        model == .automatic ? motionMap.observation(lag: lag) : nil
    }
    public func visualExample(zone: Int) -> [Float]? {
        guard zones.indices.contains(zone) else { return nil }
        if model == .automatic { return motionMap.vector.isEmpty ? nil : motionMap.vector }
        return limbs.vectors.indices.contains(zone) ? limbs.vectors[zone] : nil
    }
    private var repetition = Repetition()
    public init(_ setup: Setup) {
        mixedTriggers = setup.trigger == .fused && setup.zones.contains(where: \.cameraOnly)
        sources = LocalSource.learn(setup.zones)
        ensemble = setup.ensemble == true && setup.trigger == .fused ? setup.chordResponse ?? .balanced : nil
        trackPair = setup.trigger == .fused && setup.zones.count == 2 && !mixedTriggers && ensemble == nil
        zones = setup.zones
        tracks = Array(repeating: Track(), count: zones.count)
        anchoring = setup.anchor
    }
    /// The same outlines after an edit, such as a new name or a learned pad. Keep the picture
    /// the camera's shifts are measured from. A new one would treat the shifted view as home.
    convenience init(_ setup: Setup, following old: MotionTracker) {
        self.init(setup)
        guard anchoring, old.anchoring, zones.hasSameOutlines(as: old.zones) else { return }
        anchors = old.anchors
        camera = old.camera.resumed()
    }

    /// Details around the pads measure a small shift to the pixel. A camera moves every pad
    /// alike. One pad alone is a hand or an object that moved.
    private func nudged(_ raw: GrayFrame) -> Bool {
        guard count % 15 == 0, count > 0, let previous, previous.width == raw.width, previous.height == raw.height
        else { return false }
        let frame = camera.straighten(raw)
        let shifts = anchors.compactMap { $0.translation(in: frame) }.map {
            (x: Int(($0.x * Double(raw.width)).rounded()), y: Int(($0.y * Double(raw.height)).rounded()))
        }
        guard let first = shifts.first, shifts.count * 2 > anchors.count,
            shifts.allSatisfy({ abs($0.x - first.x) <= 1 && abs($0.y - first.y) <= 1 })
        else { return false }
        // One pixel is noise, and following it would make the outlines tremble.
        guard max(abs(first.x), abs(first.y)) > 1 else { return false }
        return camera.set(camera.x + first.x, camera.y + first.y)
    }

    private static func exposure(_ frame: GrayFrame, previous prev: GrayFrame) -> Int {
        let w = frame.width
        let h = frame.height
        var changes: [Int] = []
        for y in 0..<5 {
            for x in 0..<5 {
                let k = ((2 * y + 1) * h / 10) * w + (2 * x + 1) * w / 10
                changes.append(Int(frame.pixels[k]) - Int(prev.pixels[k]))
            }
        }
        let shift = changes.sorted()[12]
        return abs(shift) >= 5 ? shift : 0
    }

    /// At low capture rates one hand can rise while the other descends.
    /// Look across two *consecutive* intervals for opposite movement. The
    /// displacement is centered one frame in the past, so discount older
    /// pictures and allow at most one more frame of camera delay.
    private func descendingPad(_ frame: GrayFrame, previous: GrayFrame, lag: Double) -> String? {
        guard let earlier, earlier.width == frame.width, earlier.height == frame.height,
            (0.030...0.050).contains(frame.time - previous.time),
            (0.030...0.050).contains(previous.time - earlier.time),
            lag <= (frame.time - earlier.time) * 0.5, frame.time - earlier.time + lag <= 0.15
        else { return nil }
        let minimum = Float(0.05 * (1 + lag / 0.03))
        let shift = Self.exposure(frame, previous: earlier)
        guard let a = masks[0].strokeDirection(frame, from: earlier, exposure: shift), abs(a) > minimum,
            let b = masks[1].strokeDirection(frame, from: earlier, exposure: shift), abs(b) > minimum,
            a.sign != b.sign
        else { return nil }
        // The rising hand must already have been moving during the first
        // interval. Otherwise both differences can describe a single new
        // gesture crossing a pad edge. Use the trajectory's motion floor.
        let down = a > 0 ? 0 : 1
        guard tracks[1 - down].energy > 0.1 else { return nil }
        return zones[down].id
    }

    public func process(_ raw: GrayFrame, lag: Double = 0, pose: [Point] = []) -> MotionResult {
        if anchoring && (camera.follow(raw) || nudged(raw)) {
            // Compare this picture with the last one from the same place.
            previous = unaltered.map(camera.straighten)
            earlier = nil
        }
        let frame = camera.straighten(raw)
        defer { unaltered = raw }
        let w = frame.width
        let h = frame.height
        defer {
            earlier = trackPair ? previous : nil
            previous = frame
            count += 1
        }
        guard let prev = previous, prev.width == w, prev.height == h else {
            tracks = Array(repeating: Track(), count: zones.count)
            lastHand = -1
            forest = ContactForest()
            history = VisualHistory()
            limbs = LimbTracker()
            sparse = SparseApproach()
            motionMap = SceneMotion()
            repetition = Repetition()
            descriptors = []
            background = frame.pixels
            masks = zones.map { Mask($0, w, h) }
            if anchoring, anchors.isEmpty || !anchors.allSatisfy({ $0.fits(frame) }) {
                anchors = zones.map { FeatureAnchor(frame, zone: $0) }
            }
            return MotionResult(focus: [], scene: Focus([]), strikes: [], energy: 0, contact: nil)
        }
        // A lighting or auto-exposure step changes the whole frame at once.
        // Estimate its signed offset from a sparse grid before testing motion.
        let exposure = Self.exposure(frame, previous: prev)
        var evidence: [(zone: Int, score: Double)] = []
        var strokes: [Stroke] = []
        var energy = 0.0
        var approach = false
        let dt = min(0.25, max(0.001, frame.time - prev.time))
        let lead = predict ? min(1, max(0, lag) / 0.05) : 0
        let horizon = predict ? max(0, lag) : 0
        let model = self.model.resolved(horizon: horizon)
        // Keep the causal window warm when camera age fluctuates across a boundary.
        let temporal = self.model == .round4 || model == .temporal
        let sustain = exp(-dt / 0.080)
        var candidates: [Candidate] = []
        descriptors.removeAll(keepingCapacity: true)
        for i in zones.indices {
            let zone = zones[i]
            let motion = masks[i].measure(
                frame, prev, background, exposure, spatial: temporal || model == .boosted)
            let value = motion.energy
            let direction = motion.direction
            energy = max(energy, value)
            // Mean luma change above the 9-level dead band. Require a new
            // upswing in the same polygon, not a continuously moving arm.
            if !zone.cameraOnly && dt <= 0.1 && value > max(10, 1.5 * tracks[i].energy) {
                approach = true
            }
            var track = tracks[i]
            if value > 0.1 { track.trajectory.update(motion.center, at: frame.time) }
            let strength = value / (1 + track.floor * 0.48)
            track.recent = max(strength, sustain * track.recent)
            let momentum = exp(-dt / 0.052)
            track.approach = track.approach * momentum + track.lift * (1 - momentum)
            track.lift = track.lift * momentum - direction * strength * (1 - momentum)
            if temporal || model == .boosted {
                var descriptor = [
                    zone.instrument.isKick ? 1.0 : 0.0, log1p(value), log1p(strength), direction,
                    track.lift, track.approach, log1p(track.recent), log1p(track.floor),
                ]
                for j in 0..<4 {
                    descriptor.append(log1p(motion.cells[j] * 4))
                    descriptor.append(motion.cells[j + 4] / (0.1 + motion.cells[j]))
                }
                descriptors.append(descriptor)
            }
            var score = strength * (1 + 0.2 * direction)
            if model != .automatic && zone.instrument.isKick {
                // A foot lifts before it descends. With a stale camera, the
                // visible lift is stronger evidence than the opposite pedal's rebound.
                let landing = strength * (1 + 0.88 * direction)
                let raised = max(0, track.approach + track.lift) * 1.5
                score = landing * (1 - lead) + raised * lead
            } else if predict, let p = track.trajectory.predicted(after: lag), !zone.contains(p) {
                score *= 1 - 0.55 * lead
            }
            if pose.contains(where: zone.contains) { score *= 1.7 }
            if motion.entering {
                let box = CGRect(
                    x: Double(motion.left) / Double(w), y: Double(motion.top) / Double(h),
                    width: Double(motion.right - motion.left) / Double(w),
                    height: Double(motion.bottom - motion.top) / Double(h))
                let localized = Double(motion.right - motion.left) < Double(masks[i].span) * 0.80
                strokes.append(Stroke(zone: i, box: box, strength: value, localized: localized))
            }
            if !zone.cameraOnly {
                evidence.append((i, score))
            }
            candidates.append((i, value, direction, motion.bottom))
            tracks[i] = track
        }
        // Capture the zone index before the geometry sort. Keep ties as
        // empty observations so missing motion never shifts the frame clock.
        var pairSide: Int?
        if model == .automatic, candidates.count == 2, evidence.count == 2, dt <= 0.15,
            candidates[0].value != candidates[1].value
        {
            pairSide = candidates[0].value > candidates[1].value ? candidates[0].index : candidates[1].index
        }
        // Geometry breaks ties consistently after assignment or display order changes.
        if model == .automatic {
            func before(_ a: Int, _ b: Int) -> Bool {
                let p = zones[a].center
                let q = zones[b].center
                return p.x == q.x ? p.y < q.y : p.x < q.x
            }
            strokes.sort { before($0.zone, $1.zone) }
            candidates.sort { before($0.index, $1.index) }
            evidence.sort { before($0.zone, $1.zone) }
        }
        let tips = Stroke.contacts(strokes)
        let confidence = temporal ? history.classify(descriptors, time: frame.time, lead: horizon) : []
        let boosted = model == .boosted ? forest.classify(descriptors, at: frame.time, lag: horizon) : []
        let direct = tips.filter { !zones[$0].cameraOnly }
        let winner = evidence.max { $0.score < $1.score }
        var focus = tips.isEmpty ? (winner.map { [$0.zone] } ?? []) : direct
        let repeated = repetition.project(direct, at: frame.time, lag: horizon)
        if model != .regional {
            if let repeated, direct.count <= 1 {
                focus = [repeated]
            } else if tips.isEmpty, let winner {
                if model == .boosted {
                    let ranked = evidence.map(\.zone).sorted { boosted[$0] > boosted[$1] }
                    focus =
                        Array(ranked.prefix(1))
                        + ranked.dropFirst().filter { boosted[$0] >= MotionWeights.threshold }.prefix(2)
                } else if model == .temporal {
                    let probabilities = confidence.map(\.zone)
                    let ranked = evidence.map(\.zone).sorted { probabilities[$0] > probabilities[$1] }
                    if let first = ranked.first, probabilities[first] > 0.16 {
                        focus = [first] + ranked.dropFirst().filter { probabilities[$0] >= 0.48 }.prefix(2)
                    }
                } else if model == .flow {
                    // Foot and hand need not compete for a single spot.
                    // Only add a second limb if both show a strong approach.
                    let foot = evidence.filter { zones[$0.zone].instrument.isKick }.max { $0.score < $1.score }
                    let hand = evidence.filter { !zones[$0.zone].instrument.isKick }.max { $0.score < $1.score }
                    if let foot, let hand {
                        let down = candidates[foot.zone].direction
                        let pedal = tracks[foot.zone]
                        let landing = down > 0.65 && (pedal.approach > 0.06 || foot.score > 2.2)
                        if foot.score > 0.85 && (landing || lead > 0.5) {
                            focus = [foot.zone]
                            if hand.score > 2.5 && candidates[hand.zone].value > tracks[hand.zone].floor * 1.4 {
                                focus.append(hand.zone)
                            }
                        } else if winner.zone == foot.zone, hand.score > 0.75 && down < 0 && lead == 0 {
                            focus = [hand.zone]
                        }
                    }
                }
            }
        }
        var directContact = false
        var evidenceByZone: [Int: Float] = [:]
        var rebound: Focus.Rebound?
        if model == .automatic {
            let descending = descendingPad(frame, previous: prev, lag: horizon)
            motionMap.advance(frame, previous: prev, exposure: exposure, descending: descending)
            let approach = sparse.project(frame, resting: background, dt: dt, lag: horizon, zones: zones)
            if !tips.isEmpty && direct.isEmpty {
                focus = []
            } else if sparse.isolated {
                // A visible descending tip takes precedence over a rhythmic guess.
                if let approach, horizon >= 0.02,
                    approach.count > 1 || direct.isEmpty
                        || (direct.count == 1 && (sparse.fresh || repeated == nil))
                {
                    focus = approach
                }
                directContact =
                    (horizon < 0.025 && !direct.isEmpty && focus == direct)
                    || (sparse.fresh && focus == approach)
                    || (repeated != nil && focus.first == repeated)
            } else if direct.count < 2, direct.allSatisfy({ zones[$0].visual?.isScene == true }) {
                // Keep two distinct tips, or a clear tip on an unlearned pad.
                // Regional guesses can still compete with learned patches.
                let localized = motionMap.locate(
                    zones, fallback: focus, sources: sources, lag: horizon, ensemble: ensemble, reboundStart: earlier?.time)
                focus = localized.zones
                evidenceByZone = localized.evidence
                if var comparison = localized.rebound {
                    // The longer motion can belong to the previous strike.
                    // A recent reversal matters even if the neighbor also
                    // descends. Require a measured sign in each interval.
                    let short = comparison.fallback
                    let down = masks[1 - short].strokeDirection(frame, from: prev, exposure: exposure) ?? 0
                    let other = masks[short].strokeDirection(frame, from: prev, exposure: exposure) ?? 0
                    if other > 0, let earlier,
                        let first = masks[short].strokeDirection(
                            prev, from: earlier, exposure: Self.exposure(prev, previous: earlier)), first < 0
                    {
                        comparison.returning = true
                    }
                    if down <= other || comparison.returning { rebound = comparison }
                }
            }
        }
        if [.round6, .forecast, .round5, .limbs, .guided].contains(model) {
            limbs.advance(frame, previous: prev, zones: zones)
            if model == .limbs || model == .guided || !limbs.isolated
                || zones.contains(where: { $0.visual != nil })
            {
                if model == .limbs || model == .round5 {
                    focus = limbs.classify(zones, lead: horizon)
                } else {
                    focus = limbs.forecast(zones, lead: horizon, repeating: model != .forecast)
                }
            } else if horizon >= 0.02,
                let path = sparse.project(frame, resting: background, dt: dt, lag: horizon, zones: zones),
                path.count > 1 || direct.isEmpty
            {
                focus = path
            }
        }
        let strikes = cameraStrikes(
            candidates, tips: tips, frame: frame, dt: dt,
            probabilities: model == .temporal ? confidence.map(\.strike) : [])
        let scene = Focus(focus, directContact: directContact, evidence: evidenceByZone, rebound: rebound)
        return MotionResult(
            focus: focus, scene: scene, strikes: strikes, energy: energy,
            contact: focus.first.flatMap { tracks[$0].trajectory.predicted(after: lag) }, approach: approach,
            pairSide: pairSide)
    }
    /// Detect an entering tip in isolation, a downward push at a pedal,
    /// or the first deceleration after a motion peak in a crowded scene.
    private func cameraStrikes(
        _ candidates: [Candidate], tips: [Int], frame: GrayFrame, dt: Double, probabilities: [Double]
    ) -> [(
        Int, Int
    )] {
        let w = frame.width
        var strikes: [(Int, Int)] = []
        var hand: (zone: Int, strength: Double, velocity: Int)?
        for (i, value, direction, edge) in candidates {
            let zone = zones[i]
            var track = tracks[i]
            let strength = value / (1 + track.floor * 0.48)
            if value < max(0.85, track.floor * 0.85) { track.armed = true }
            let rising = value > max(1.45, track.floor * 1.6) && value > track.energy * 1.09
            let foot = model == .automatic ? (rising && track.armed && direction > 0.4) : zone.instrument.isKick
            let ready = frame.time - track.lastStrike > 0.056
            var trigger = false
            if !tips.isEmpty {
                let start = (masks[i].indices.first ?? 0) / w
                let end = (masks[i].indices.last ?? 0) / w
                let depth = Double(edge - start) / Double(max(1, end - start))
                let contactDepth = model == .automatic ? 0.47 : 0.415
                trigger =
                    tips.contains(i) && value > 0.6 && edge > track.front && depth > contactDepth
                    && direction > -0.18
            } else if model == .automatic && sparse.isolated {
                // Broad, abrupt taps can cover a pad without a distinct tip.
                trigger = track.energy == 0 && value > 7 && track.armed
            } else if foot {
                trigger = rising && track.armed && direction > 0.4
            } else {
                let decelerating =
                    dt < 0.090 && frame.time - track.lastStrike > dt + 0.001 && value < track.energy * 0.91
                    && track.energy > track.previousEnergy
                let peak = track.energy > max(1.65, track.floor * 1.40)
                let impulse = track.energy == 0 && value > 7
                trigger = impulse || (peak && decelerating && track.previousDirection > -0.2)
            }
            if !probabilities.isEmpty {
                let probability = probabilities[i]
                // Resolve crowded decelerations with visual confidence. A
                // local peak can also recover a second limb during a chord.
                if !foot && tips.isEmpty && !mixedTriggers {
                    let contactPeak =
                        track.contact > 0.18 && track.contact > track.lastContact && probability <= track.contact
                        && track.energy > 0.25
                    if contactPeak && ready && frame.time - track.lastStrike > 0.085 {
                        let peak = Float(max(value, track.energy) / 16)
                        strikes.append((i, max(1, zone.calibration.velocity(peak))))
                        track.lastStrike = frame.time
                        track.armed = false
                        trigger = false
                    } else if probability < 0.075 && track.contact < 0.075 && track.energy > 0 {
                        trigger = false
                    }
                }
                track.lastContact = track.contact
                track.contact = probability
            }
            track.previousDirection = direction
            track.previousEnergy = track.energy
            track.front = edge
            if trigger && ready && (!mixedTriggers || zone.cameraOnly) {
                let velocity = max(1, zone.calibration.velocity(Float(max(value, track.energy) / 16)))
                if foot || (model == .automatic && tips.contains(i)) {
                    strikes.append((i, velocity))
                } else if max(strength, track.energy) > (hand?.strength ?? 0), frame.time - lastHand > 0.055 {
                    hand = (i, max(strength, track.energy), velocity)
                }
                track.armed = false
                track.lastStrike = frame.time
            }
            track.floor += (1 - exp(-dt / 0.25)) * (value - track.floor)
            track.energy = value
            tracks[i] = track
        }
        if let hand {
            strikes.append((hand.zone, hand.velocity))
            lastHand = frame.time
        }
        return strikes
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
