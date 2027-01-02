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
    private(set) var template: [Float]
    // Optional to keep previously saved 20 × 12 and limb profiles readable.
    let typicalLevel: Float?
    let consistency: Float?
    // Nil for older guides and for gestures without clear opposing motion.
    // Save only the result, never the other pad's identity or any frames.
    enum Descent: String, Codable, Sendable { case confirmed, contradicted }
    var descent: Descent?
    public init?(examples: [[Float]]) {
        guard !examples.isEmpty, examples.count <= 6 else { return nil }
        let width = examples[0].count
        guard width == Self.width || width == SceneMotion.width else { return nil }
        var sum = [Float](repeating: 0, count: width)
        var total: Float = 0
        for vector in examples {
            guard vector.count == width else { return nil }
            let length = sqrt(dot(vector, vector))
            guard length.isFinite && length > 0.001 else { return nil }
            total += length
            for i in sum.indices { sum[i] += vector[i] / length }
        }
        let length = sqrt(dot(sum, sum))
        guard length > 0.001 else { return nil }
        template = sum.map { $0 / length }
        typicalLevel = total / Float(examples.count)
        consistency = length / Float(examples.count)
    }
    public var isScene: Bool { template.count == SceneMotion.width }
    /// A scene profile is a stack of pictures, so it can move with the camera. What it
    /// never saw stays empty. Nil if nothing learned is left in view.
    func moved(by d: Point) -> VisualProfile? {
        guard isScene, d.length > 0 else { return self }
        let w = SceneMotion.columns, h = SceneMotion.rows
        let x = d.x * Double(w), y = d.y * Double(h)
        let left = Int(x.rounded(.down)), up = Int(y.rounded(.down))
        let fx = Float(x - x.rounded(.down)), fy = Float(y - y.rounded(.down))
        var result = [Float](repeating: 0, count: template.count)
        for start in stride(from: 0, to: template.count, by: w * h) {
            for row in 0..<h {
                for column in 0..<w {
                    let value = template[start + row * w + column]
                    guard value != 0 else { continue }
                    for (i, a) in [(left, 1 - fx), (left + 1, fx)] where (0..<w).contains(column + i) {
                        for (j, b) in [(up, 1 - fy), (up + 1, fy)] where (0..<h).contains(row + j) {
                            result[start + (row + j) * w + column + i] += a * b * value
                        }
                    }
                }
            }
        }
        let length = sqrt(dot(result, result))
        guard length > 0.2 else { return nil }
        var copy = self
        copy.template = result.map { $0 / length }
        return copy
    }
    var valid: Bool {
        (isScene || template.count == Self.width || template.count == 720 || template.count == 6720
            || template.count == 7920)
            && abs(dot(template, template) - 1) < 0.001
            && (typicalLevel.map { $0.isFinite && $0 > 0 } ?? true)
            && (consistency.map { (0...1.001).contains($0) } ?? true)
    }
    func similarity(_ vector: [Float]) -> Float {
        guard vector.count == template.count, isScene || template.count == Self.width else { return 0 }
        return dot(template, vector) / max(0.00001, sqrt(dot(vector, vector)))
    }
}

@inline(__always) private func dot(_ x: [Float], _ y: [Float], start: Int = 0, count: Int? = nil) -> Float {
    // All feature lengths are multiples of eight. Use SIMD so the
    // reduction can be vectorized without reassociation across time slices.
    var result = SIMD8<Float>.zero
    x.withUnsafeBytes { a in
        y.withUnsafeBytes { b in
            for i in stride(from: 0, to: count ?? x.count, by: 8) {
                let lhs = a.loadUnaligned(fromByteOffset: i * 4, as: SIMD8<Float>.self)
                let rhs = b.loadUnaligned(fromByteOffset: (i + start) * 4, as: SIMD8<Float>.self)
                result += lhs * rhs
            }
        }
    }
    return result.sum()
}

extension Instrument {
    fileprivate var isCymbal: Bool { self == .hiHat || self == .ride || self == .crash1 || self == .crash2 }
}

struct LimbTracker {
    private var recurrence = MotionRecurrence()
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

    /// A cymbal swing often has less local motion than a pad or pedal.
    /// Require independent evidence even when the lead voice is weak.
    static func prune(_ scores: [Float], zones: [Zone]) -> [Int] {
        let ranked = zones.indices.filter { !zones[$0].cameraOnly }.sorted { scores[$0] > scores[$1] }
        var selected = [Int]()
        var hands = 0
        var feet = 0
        for i in ranked {
            let instrument = zones[i].instrument
            let floor: Float = instrument.isCymbal ? 0.40 : 0.55
            if !selected.isEmpty && scores[i] < floor { continue }
            if instrument.isKick {
                guard feet < 2 else { continue }
                feet += 1
            } else {
                guard hands < 2 else { continue }
                hands += 1
            }
            selected.append(i)
            if selected.count == 3 { break }
        }
        return selected
    }

    mutating func forecast(_ zones: [Zone], lead: Double, repeating: Bool) -> [Int] {
        let ms = Float(max(0, min(80, lead * 1000)))
        let lags: [Float] = [0, 30, 50, 80]
        let upper = lags.firstIndex { $0 >= ms } ?? 3
        let lower = max(0, upper - 1)
        let blend = (ms - lags[lower]) / max(1, lags[upper] - lags[lower])
        let weights = ForecastWeights.coefficients
        func score(_ i: Int, _ horizon: Int) -> Float {
            let head = horizon * Instrument.allCases.count + zones[i].instrument.index
            let start = head * (ForecastWeights.width + 1)
            return weights[start] + dot(vectors[i], weights, start: start + 1, count: ForecastWeights.width)
        }
        let measured = zones.indices.map { score($0, 0) }
        let echo =
            repeating
            ? recurrence.project(
                time: frames.last!.time, fields: frames.last!.fields, measured: measured, lead: lead
            ) : nil
        let mix: [Float] = [0, 0.15, 0.5, 0.85]
        let strength = mix[lower] * (1 - blend) + mix[upper] * blend
        let scores = zones.indices.map { i -> Float in
            var s = ms == 0 ? measured[i] : score(i, lower) * (1 - blend) + score(i, upper) * blend
            if let echo {
                let weight = strength * echo.confidence * (zones[i].instrument.isCymbal ? 1 : 0.75)
                s += weight * (echo.scores[i] - s)
            }
            if let profile = zones[i].visual {
                let affinity = profile.similarity(vectors[i])
                if affinity > 0 { s += 0.4 * (affinity - 0.5) }
            }
            return s
        }
        return Self.prune(scores, zones: zones)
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
    private var crowdedUntil = -Double.infinity
    private var visibleAt = -Double.infinity
    private var startedAt = -Double.infinity
    private(set) var fresh = false
    private(set) var isolated = false
    mutating func project(_ frame: GrayFrame, resting: [UInt8], dt: Double, lag: Double, zones: [Zone]) -> [Int]?
    {
        let w = frame.width
        let h = frame.height
        // Reject a whole run of frames after a broad foreground change.
        // An isolated frame during a busy gesture is weak tip evidence.
        isolated = frame.time > crowdedUntil
        // Keep separate connected foreground regions, even when one hand
        // passes directly above another. A column maximum loses the upper
        // tip in that case. Bound the work before starting the flood fill.
        var mask = [Bool](repeating: false, count: resting.count)
        var changed = [Int]()
        for i in resting.indices where abs(Int(frame.pixels[i]) - Int(resting[i])) > 24 {
            mask[i] = true
            changed.append(i)
            if changed.count > resting.count / 18 {
                crowdedUntil = frame.time + 0.4
                isolated = false
                last = []
                return nil
            }
        }
        var tips = [Point]()
        var region = [Int]()
        for seed in changed where mask[seed] {
            region.removeAll(keepingCapacity: true)
            region.append(seed)
            mask[seed] = false
            var left = w, right = 0, bottom = 0
            var cursor = 0
            while cursor < region.count {
                let i = region[cursor]
                cursor += 1
                let x = i % w, y = i / w
                left = min(left, x)
                right = max(right, x)
                bottom = max(bottom, y)
                for row in max(0, y - 1)...min(h - 1, y + 1) {
                    let first = row * w + max(0, x - 1)
                    let end = row * w + min(w - 1, x + 1)
                    for j in first...end where mask[j] {
                        mask[j] = false
                        region.append(j)
                    }
                }
            }
            if right - left < 2 || region.count < 6 { continue }
            guard right - left < w / 5 else {
                last = []
                return nil
            }
            let xs = region.filter { $0 / w >= bottom - 2 }.map { $0 % w }
            tips.append(Point(Double(xs.reduce(0, +)) / Double(xs.count * w), Double(bottom) / Double(h)))
        }
        tips.sort { ($0.x, $0.y) < ($1.x, $1.y) }
        if tips.count > 4 {
            crowdedUntil = frame.time + 0.4
            isolated = false
        }
        if !tips.isEmpty {
            if frame.time - visibleAt > 0.08 { startedAt = frame.time }
            visibleAt = frame.time
        }
        fresh = frame.time - startedAt < 0.12
        defer { last = tips }
        guard (1...3).contains(tips.count), dt < 0.05 else { return nil }
        var result = [Int]()
        for tip in tips {
            let prev = last.filter { abs($0.x - tip.x) < 0.07 && abs($0.y - tip.y) < 0.19 }.min { ($0 - tip).length < ($1 - tip).length }
            let vy = prev.map { (tip.y - $0.y) / dt } ?? 0
            guard vy >= -0.1 else { continue }
            let y = tip.y + min(0.2, lag * (prev == nil ? 1.7 : min(3, vy * 0.85)))
            var distance = 0.18
            var target: Int?
            for (i, zone) in zones.enumerated() where !zone.cameraOnly {
                let center = zone.center
                let d = hypot(center.x - tip.x, center.y - y)
                if d < distance
                    || (d == distance
                        && target.map { (center.x, center.y) < (zones[$0].center.x, zones[$0].center.y) } == true)
                {
                    distance = d
                    target = i
                }
            }
            if let target, !result.contains(target) { result.append(target) }
        }
        return result.isEmpty ? nil : result
    }
}

/// A past movement can help resolve a partial stroke in a late frame. Keep
/// camera evidence only. Never feed a prediction back as a new observation.
struct MotionRecurrence {
    private struct Snapshot {
        let time: Double
        let signature: [Float]
        let measured: [Float]
        let similarities: [Float]
    }
    private var history = [Snapshot]()

    mutating func project(
        time: Double, fields: [[Float]], measured: [Float], lead: Double
    ) -> (scores: [Float], confidence: Float)? {
        if let last = history.last,
            time <= last.time || time - last.time > 0.06 || measured.count != last.measured.count
        {
            history.removeAll()
        }
        // Bound memory even on high-frame-rate cameras. A short window and
        // the preceding context must agree about the phase of a repetition.
        if history.count >= 210 { history.removeFirst() }
        var signature = [Float]()
        signature.reserveCapacity(fields.count * 64)
        for field in fields {
            for i in stride(from: 0, to: field.count, by: LimbFields.channels) {
                signature.append(field[i])
            }
        }
        let length = max(0.001, sqrt(dot(signature, signature)))
        for i in signature.indices { signature[i] /= length }
        var similarities: [Float] = [1]
        similarities.reserveCapacity(history.count + 1)
        for earlier in history.reversed() {
            similarities.append(dot(signature, earlier.signature))
        }
        let now = history.count
        history.append(Snapshot(time: time, signature: signature, measured: measured, similarities: similarities))
        guard lead > 0, now >= 32 else { return nil }
        let dt = (time - history[now - 12].time) / 12
        guard dt.isFinite, dt >= 0.001 else { return nil }
        let recent = min(24, max(4, Int((0.20 / dt).rounded())))
        let older = min(32, max(5, Int((0.267 / dt).rounded())))
        let window = recent + older
        guard now > window else { return nil }
        var best = [(offset: Int, similarity: Float)]()
        for offset in 1...(now - window) {
            let period = time - history[now - offset].time
            if period < 0.23 || period >= 3 { continue }
            // Do not compare histories straddling a change in frame cadence.
            let pastPeriod = history[now - window].time - history[now - window - offset].time
            if abs(pastPeriod - period) > 1.5 * dt { continue }
            var near: Float = 0
            var far: Float = 0
            for i in 0..<recent { near += history[now - i].similarities[offset] }
            for i in recent..<window { far += history[now - i].similarities[offset] }
            let similarity = (near / Float(recent) + 0.4 * far / Float(older)) / 1.4
            if similarity > (best.count < 7 ? 0 : best.last!.similarity) {
                let index = best.firstIndex { $0.similarity < similarity } ?? best.count
                best.insert((offset, similarity), at: index)
                if best.count > 7 { best.removeLast() }
            }
        }
        guard best.count == 7 else { return nil }
        let affinity = best.reduce(Float.zero) { $0 + $1.similarity } / 7
        let trust = min(1, max(0, (affinity - 0.75) / 0.08))
        guard trust > 0 else { return nil }
        var result = [Float](repeating: 0, count: measured.count)
        for match in best {
            var center = now - match.offset
            let target = history[center].time + min(lead, 0.08)
            while center + 1 < now, abs(history[center + 1].time - target) < abs(history[center].time - target) {
                center += 1
            }
            guard center > 0, center + 1 < now else { return nil }
            for i in result.indices {
                result[i] +=
                    max(
                        history[center - 1].measured[i], history[center].measured[i],
                        history[center + 1].measured[i]) / 7
            }
        }
        return (result, trust)
    }
}
