import Foundation

/// A time slice of a local motion field for each surface. Keep motion
/// *outside* the polygon, since a tip can approach from above or an edge.
public struct LimbFields {
    public static let side = 8
    public static let channels = 5
    public static let width = side * side * channels

    /// Integrals are shared by all surfaces, including overlapping ones.
    /// Down and up, left and right are independent evidence. A passing shaft
    /// and an approaching tip must not cancel in a single signed sum.
    public static func extract(_ frame: GrayFrame, previous: GrayFrame, zones: [Zone]) -> [[Float]] {
        let w = frame.width
        let h = frame.height
        let pitch = frame.width + 1
        let size = pitch * (h + 1)
        guard w >= 3, h >= 3, w == previous.width, h == previous.height else {
            return zones.map { _ in [Float](repeating: 0, count: width) }
        }
        var sums = [SIMD8<Float>](repeating: .zero, count: size)
        let a = frame.pixels
        let b = previous.pixels
        for y in 0..<h {
            var row = SIMD8<Float>.zero
            for x in 0..<w {
                let i = y * w + x
                let delta = Int(a[i]) - Int(b[i])
                if abs(delta) > 4 && y > 0 && y + 1 < h && x > 0 && x + 1 < w {
                    let gy = Float(Int(a[i + w]) + Int(b[i + w]) - Int(a[i - w]) - Int(b[i - w])) * 0.25
                    let gx = Float(Int(a[i + 1]) + Int(b[i + 1]) - Int(a[i - 1]) - Int(b[i - 1])) * 0.25
                    let dt = Float(delta)
                    let e = min(60, abs(dt) - 4)
                    let u = -2 * dt * e / (gx * gx + gy * gy + dt * dt + 12)
                    let v = gy * u
                    let z = gx * u
                    row += SIMD8<Float>(e, max(0, v), max(0, -v), max(0, z), max(0, -z), 0, 0, 0)
                }
                let j = (y + 1) * pitch + x + 1
                sums[j] = sums[j - pitch] + row
            }
        }
        return zones.map { zone in
            func boundaries(_ values: [Double], _ count: Int) -> [Int] {
                let low = values.min() ?? 0
                let high = values.max() ?? 1
                let middle = Double(count) * (low + high) / 2
                let step = max(1, Double(count) * (high - low) * 0.375)
                return (0...side).map { i in
                    max(0, min(count, Int((middle + Double(i - side / 2) * step).rounded())))
                }
            }
            let xs = boundaries(zone.points.map(\.x), w)
            let ys = boundaries(zone.points.map(\.y), h)
            var result = [Float]()
            result.reserveCapacity(width)
            for j in 0..<side {
                let y0 = ys[j] * pitch
                let y1 = ys[j + 1] * pitch
                for i in 0..<side {
                    let x0 = xs[i]
                    let x1 = xs[i + 1]
                    let r = sums[y1 + x1] - sums[y1 + x0] - sums[y0 + x1] + sums[y0 + x0]
                    let scale = 1 / Float(max(1, (x1 - x0) * (ys[j + 1] - ys[j])))
                    for c in 0..<channels { result.append(sqrt(max(0, r[c] * scale))) }
                }
            }
            return result
        }
    }
}

/// One normalized causal history per guided impact. The mean direction
/// describes a motion pattern rather than the strength of the six strokes.
public struct VisualProfile: Codable, Equatable, Sendable {
    static let offsets = [0, 1, 2, 4, 7]
    public static let width = LimbFields.width * offsets.count
    let template: [Float]
    public init?(examples: [[Float]]) {
        guard !examples.isEmpty, examples.count <= 6 else { return nil }
        var sum = [Float](repeating: 0, count: Self.width)
        for vector in examples {
            guard vector.count == Self.width else { return nil }
            let length = sqrt(dot(vector, vector))
            guard length.isFinite && length > 0.001 else { return nil }
            for i in sum.indices { sum[i] += vector[i] / length }
        }
        let length = sqrt(dot(sum, sum))
        guard length > 0.001 else { return nil }
        template = sum.map { $0 / length }
    }
    var valid: Bool { template.count == Self.width && abs(dot(template, template) - 1) < 0.001 }
    func similarity(_ vector: [Float]) -> Float {
        guard vector.count == Self.width, template.count == Self.width else { return 0 }
        return dot(template, vector) / max(0.00001, sqrt(dot(vector, vector)))
    }
}

@inline(__always) private func dot(_ x: [Float], _ y: [Float], start: Int = 0) -> Float {
    // Aligned block length (1600). Use independent accumulators so the
    // reduction can be vectorized without reassociation across time slices.
    var result = SIMD8<Float>.zero
    x.withUnsafeBytes { a in
        y.withUnsafeBytes { b in
            for i in stride(from: 0, to: x.count, by: 8) {
                let lhs = a.loadUnaligned(fromByteOffset: i * 4, as: SIMD8<Float>.self)
                let rhs = b.loadUnaligned(fromByteOffset: (i + start) * 4, as: SIMD8<Float>.self)
                result += lhs * rhs
            }
        }
    }
    return result.sum()
}

struct LimbTracker {
    private var frames: [(time: Double, fields: [[Float]])] = []
    private(set) var vectors: [[Float]] = []
    private var density = 0.0
    private(set) var isolated = true

    mutating func advance(_ frame: GrayFrame, previous: GrayFrame, zones: [Zone]) {
        let dt = frame.time - previous.time
        if dt <= 0 || dt > 0.15 { self = Self() }
        let fields = LimbFields.extract(frame, previous: previous, zones: zones)
        frames.append((frame.time, fields))
        frames.removeAll { frame.time - $0.time > 0.25 }
        let history = VisualProfile.offsets.map { d in
            (frames.last { $0.time <= frame.time - Double(d) / 60 + 1e-6 } ?? frames[0]).fields
        }
        vectors = zones.indices.map { i in history.flatMap { $0[i] } }
        // Very sparse movement has unambiguous isolated tips. Keep the
        // geometric tip path for it. Smooth across pauses and individual frames.
        var changed = 0
        for i in stride(from: 0, to: frame.pixels.count, by: 7) {
            if abs(Int(frame.pixels[i]) - Int(previous.pixels[i])) > 4 { changed += 1 }
        }
        let fraction = Double(changed * 7) / Double(frame.pixels.count)
        density += (fraction - density) * (1 - exp(-max(0, dt) / 0.14))
        isolated = density < (isolated ? 0.02 : 0.014)
    }

    static func rank(_ scores: [Float], zones: [Zone]) -> [Int] {
        // Preserve independent pedal contacts and both stick peaks. Never
        // promote an audio-disabled pad, or turn one arm into three sticks.
        let ranked = scores.indices.filter { !zones[$0].cameraOnly }.sorted { scores[$0] > scores[$1] }
        var selected = [Int]()
        var hands = 0
        var feet = 0
        for i in ranked.prefix(3) {
            if !selected.isEmpty && scores[i] < LimbWeights.threshold { break }
            if zones[i].instrument.isKick { feet += 1 } else { hands += 1 }
            if hands <= 2 && feet <= 2 { selected.append(i) }
        }
        return selected
    }

    func classify(_ zones: [Zone], lead: Double) -> [Int] {
        let ms = Float(max(0, min(80, lead * 1000)))
        let lags: [Float] = [0, 30, 50, 80]
        let upper = lags.firstIndex { $0 >= ms } ?? 3
        let lower = max(0, upper - 1)
        let blend = (ms - lags[lower]) / max(1, lags[upper] - lags[lower])
        let weights = LimbWeights.coefficients
        let scores: [Float] = zones.indices.map { i in
            let x = vectors[i]
            let type = zones[i].instrument.isKick ? 0 : 1
            let scale = 0.7 + sqrt(dot(x, x) / Float(x.count))
            func score(_ bin: Int) -> Float {
                let start = (bin * 2 + type) * 2 * (x.count + 1)
                let logit = start + x.count + 1
                let a = weights[start] + dot(x, weights, start: start + 1)
                let b = weights[logit] + dot(x, weights, start: logit + 1) / scale
                return (1 - LimbWeights.mix) * a + LimbWeights.mix / (1 + exp(-b))
            }
            var result = blend == 1 ? score(upper) : (1 - blend) * score(lower) + blend * score(upper)
            if let profile = zones[i].visual {
                let affinity = profile.similarity(x)
                if affinity > 0 { result += 0.4 * (affinity - 0.5) }
            }
            return result
        }
        return Self.rank(scores, zones: zones)
    }
}

/// In sparse scenes the lowest point of each compact foreground object is
/// often clearer than its motion inside any pad. Track it even above a pad.
struct SparseApproach {
    private var last: [Point] = []
    mutating func project(_ frame: GrayFrame, resting: [UInt8], dt: Double, lag: Double, zones: [Zone]) -> [Int]?
    {
        let w = frame.width
        let h = frame.height
        var columns = [Int](repeating: -1, count: w)
        var count = 0
        for i in resting.indices where abs(Int(frame.pixels[i]) - Int(resting[i])) > 24 {
            columns[i % w] = i / w
            count += 1
            if count > resting.count / 18 {
                last = []
                return nil
            }
        }
        var tips = [Point]()
        var start = 0
        while start < w {
            if columns[start] < 0 {
                start += 1
                continue
            }
            var end = start
            while end + 1 < w && columns[end + 1] >= 0 { end += 1 }
            defer { start = end + 1 }
            if end - start < 2 { continue }
            guard end - start < w / 5 else {
                last = []
                return nil
            }
            let bottom = columns[start...end].max()!
            let xs = (start...end).filter { columns[$0] >= bottom - 2 }
            tips.append(Point(Double(xs.reduce(0, +)) / Double(xs.count * w), Double(bottom) / Double(h)))
        }
        defer { last = tips }
        guard (1...2).contains(tips.count), dt < 0.05 else { return nil }
        var result = [Int]()
        for tip in tips {
            let prev = last.filter { abs($0.x - tip.x) < 0.07 }.min { ($0 - tip).length < ($1 - tip).length }
            let vy = prev.map { (tip.y - $0.y) / dt } ?? 0
            guard vy >= -0.1 else { continue }
            let y = tip.y + min(0.2, lag * (prev == nil ? 1.7 : min(3, vy * 0.85)))
            var distance = 0.18
            var target: Int?
            for (i, zone) in zones.enumerated() where !zone.cameraOnly {
                let center = zone.center
                let d = hypot(center.x - tip.x, center.y - y)
                if d < distance {
                    distance = d
                    target = i
                }
            }
            if let target, !result.contains(target) { result.append(target) }
        }
        return result.isEmpty ? nil : result
    }
}
