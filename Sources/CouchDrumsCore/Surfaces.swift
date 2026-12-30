import Foundation

/// Level-independent early autocorrelation and energy decay. These values
/// describe the local mic and surface together. No waveform is persisted.
public struct SurfaceSignature: Codable, Equatable, Sendable {
    let values: [Float]
    // Only for the guide's common mic gate. Timbre matching ignores level.
    let attackRMS: Float?
    // Optional so profiles learned before spectral matching still decode.
    private let bands: [Float]?
    // Twelve signed time-bin averages capture the low-frequency attack
    // shape. Only an aggregate over six examples is saved with a setup.
    private let shape: [Float]?
    private let shapeSpread: Float?
    private static let edges = [0, 1, 2, 3, 4, 6, 8, 11, 15, 20, 26, 34, 46, 64, 84]
    static let lags = [1, 2, 3, 5, 8, 12, 18, 24, 32, 48, 64, 80]
    static let count = lags.count + 1
    public init?(samples: [Float], rate: Double, monitorBound: Float = 0) {
        variance = nil
        bandVariance = nil
        shapeSpread = nil
        spread = nil
        bandSpread = nil
        guard (16000...192000).contains(rate), samples.count >= Int((rate * 0.005).rounded()) else { return nil }
        let n = Int((rate * 0.005).rounded())
        let x = samples.prefix(n)
        // The delayed speaker envelope is deliberately an upper bound.
        // Fall back to video if the captured attack may be monitor dominated.
        guard monitorBound == 0 || (x.map(abs).max() ?? 0) > monitorBound * 2.5 else { return nil }
        let power = x.reduce(Float(0)) { $0 + $1 * $1 }
        guard power.isFinite && power > 1e-7 else { return nil }
        attackRMS = min(1, sqrt(power / Float(n)))
        var bins = [Float](repeating: 0, count: 12)
        for i in 0..<n { bins[i * bins.count / n] += x[i] }
        let length = sqrt(bins.reduce(Float(0)) { $0 + $1 * $1 })
        shape = length > 0.0001 ? bins.map { $0 / length } : nil
        var a = [Float]()
        for lag in Self.lags {
            let step = max(1, Int((Double(lag) * rate / 48000).rounded()))
            var sum: Float = 0
            for i in step..<n { sum += x[i] * x[i - step] }
            a.append(sum / power)
        }
        a.append(x.suffix(n / 2).reduce(Float(0)) { $0 + $1 * $1 } / power)
        values = a
        // Sum Goertzel powers in widening frequency bands. A 5 ms attack
        // gives 200 Hz bins. Subtracting mean log energy cancels input gain.
        // This runs on the control queue only, never in the audio callback.
        var spectrum = [Float]()
        if n >= 2 * Self.edges.last! {
            for (lo, hi) in zip(Self.edges, Self.edges.dropFirst()) {
                var energy = 0.0
                for k in lo..<hi {
                    let c = 2 * cos(2 * Double.pi * Double(k) / Double(n))
                    var a = 0.0
                    var b = 0.0
                    for sample in x {
                        let next = Double(sample) + c * a - b
                        b = a
                        a = next
                    }
                    energy += max(0, a * a + b * b - c * a * b)
                }
                spectrum.append(Float(0.5 * log(max(energy, Double(power) * 1e-8))))
            }
        }
        let mean = spectrum.reduce(0, +) / Float(max(1, spectrum.count))
        bands = spectrum.isEmpty ? nil : spectrum.map { $0 - mean }
    }
    // Sum of the component variances over six guide taps. Missing spread
    // means a pre-R8 profile. It cannot authorize an acoustic substitution.
    private let spread: Float?
    private let bandSpread: Float?
    // Aggregate per-feature sample variance. No example waveforms or raw
    // spectra survive the six-tap guide.
    private let variance, bandVariance: [Float]?
    private static func distance(_ x: [Float], _ y: [Float]) -> Float {
        var d: Float = 0
        for i in x.indices {
            let e = x[i] - y[i]
            d += e * e
        }
        return d
    }
    private init(
        _ mean: [Float], bands: [Float]?, spread: Float, bandSpread: Float?,
        variance: [Float], bandVariance: [Float]?, contour: (mean: [Float], spread: Float, variance: [Float])?
    ) {
        attackRMS = nil
        self.variance = variance
        self.bandVariance = bandVariance
        shape = contour?.mean
        shapeSpread = contour?.spread
        values = mean
        self.bands = bands
        self.spread = spread
        self.bandSpread = bandSpread
    }
    var valid: Bool {
        guard values.count == Self.count, values.allSatisfy({ (-1...1).contains($0) }),
            [spread, bandSpread, shapeSpread].compactMap({ $0 }).allSatisfy({ $0.isFinite && $0 >= 0 })
        else { return false }
        for (v, width) in [(variance, Self.count), (bandVariance, Self.edges.count - 1)] {
            if let v, v.count != width || !v.allSatisfy({ $0.isFinite && $0 >= 0 }) { return false }
        }
        if let shape, shape.count != 12 || !shape.allSatisfy({ (-1...1).contains($0) }) { return false }
        guard let bands else { return true }
        return bands.count == Self.edges.count - 1 && bands.allSatisfy { abs($0) < 20 }
    }
    public static func learn(_ strikes: [Self]) -> Self? {
        guard strikes.count == 6, strikes.allSatisfy(\.valid) else { return nil }
        func stats(_ samples: [[Float]]) -> (mean: [Float], spread: Float, variance: [Float])? {
            guard samples.count == 6 else { return nil }
            let mean = samples[0].indices.map { i in samples.reduce(Float(0)) { $0 + $1[i] } / 6 }
            let variance = mean.indices.map { i in
                samples.reduce(Float.zero) { total, x in
                    let delta = x[i] - mean[i]
                    return total + delta * delta / 5
                }
            }
            return (mean, variance.reduce(0, +), variance)
        }
        let shape = stats(strikes.map(\.values))!
        let spectrum = stats(strikes.compactMap(\.bands))
        return Self(
            shape.mean, bands: spectrum?.mean, spread: shape.spread, bandSpread: spectrum?.spread,
            variance: shape.variance, bandVariance: spectrum?.variance,
            contour: stats(strikes.compactMap(\.shape)))
    }

    /// Compare between-pad distance with measured within-pad variation.
    /// Each feature family must earn its own vote, even if another separates.
    private func distinct(from other: Self, spectral: Bool) -> Bool {
        guard let a = spectral ? bands : values, let b = spectral ? other.bands : other.values,
            let u = spectral ? bandSpread : spread, let v = spectral ? other.bandSpread : other.spread
        else { return false }
        return Self.distance(a, b) > max(spectral ? 1.2 : 0.08, 1.5 * (u + v))
    }
    func distinguishable(from other: Self) -> Bool {
        distinct(from: other, spectral: false) || distinct(from: other, spectral: true)
    }
    private func trained(_ zones: [Zone]) -> [Int] {
        zones.indices.filter { !zones[$0].cameraOnly && zones[$0].acoustic?.valid == true }
    }
    public func classify(_ zones: [Zone]) -> Int? {
        guard valid else { return nil }
        let indices = trained(zones)
        guard indices.count >= 2 else { return nil }
        func nearest(_ features: [Float], limit: Float, spectral: Bool) -> Int? {
            var best = Float.infinity
            var second = Float.infinity
            var selected: Int?
            for i in indices {
                let surface = zones[i].acoustic!
                guard let profile = spectral ? surface.bands : surface.values else { return nil }
                let distance = Self.distance(features, profile)
                if distance < best {
                    second = best
                    best = distance
                    selected = i
                } else if distance < second {
                    second = distance
                }
            }
            guard let i = selected, best < limit, best < second * 0.60,
                indices.allSatisfy({ j in
                    j == i || zones[i].acoustic!.distinct(from: zones[j].acoustic!, spectral: spectral)
                })
            else { return nil }
            return i
        }
        if let timbre = nearest(values, limit: 0.45, spectral: false) { return timbre }
        guard let bands else { return nil }
        return nearest(bands, limit: Float(bands.count) * 0.7, spectral: true)
    }

    // Shared pairwise logistic ranker fitted by eval/train_timbre.py --r10.
    // Compare raw and variance-normalized distances. Pool half the
    // per-coordinate variance across bins to stabilize six-sample estimates.
    private func affinity(_ guide: Self) -> Float? {
        guard valid, guide.valid, let variance = guide.variance, let bands, let spectrum = guide.bands,
            let bandVariance = guide.bandVariance else { return nil }
        func score(_ x: [Float], _ mean: [Float], _ v: [Float], _ weights: SIMD4<Float>) -> Float {
            let total = max(1e-6, v.reduce(0, +))
            let pooled = total / Float(x.count)
            var distance: Float = 0, normalized: Float = 0
            for i in x.indices {
                let delta = x[i] - mean[i]
                distance += delta * delta
                normalized += delta * delta / (0.5 * (v[i] + pooled) + 1e-5)
            }
            let terms = SIMD4(log1p(distance / total), log1p(distance),
                              log1p(normalized / Float(x.count)), log1p(total))
            return (terms * weights).sum()
        }
        return score(values, guide.values, variance, SIMD4(-0.04321878, -1.08217473, -0.34862873, -0.86029087))
            + score(bands, spectrum, bandVariance, SIMD4(0.14882612, -0.36634252, -1.31193500, -0.27284748))
    }

    /// Only compare zones with both guides. Keep the visual winner if the
    /// guide means are within twice their estimated standard error.
    func combine(_ focus: Focus, zones: [Zone]) -> Int? {
        guard focus.zones.count == 1, let initial = focus.zones.first,
              let base = focus.evidence[initial], zones.indices.contains(initial),
              let origin = zones[initial].acoustic, let prior = affinity(origin) else { return nil }
        var best = initial, score = base + 0.15 * prior
        var tie = false
        for (i, vision) in focus.evidence where i != initial && zones.indices.contains(i) && !zones[i].cameraOnly {
            guard let other = zones[i].acoustic, let rating = affinity(other),
                let a = origin.bands, let b = other.bands,
                let u = origin.bandSpread, let v = other.bandSpread,
                let s = origin.spread, let t = other.spread else { continue }
            guard Self.distance(a, b) > max(0.4, 4 * (u + v) / 6)
                || Self.distance(origin.values, other.values) > max(0.03, 4 * (s + t) / 6)
            else { continue }
            let candidate = vision + 0.15 * rating
            if candidate > score {
                best = i
                score = candidate
                tie = false
            } else if candidate == score { tie = true }
        }
        return tie ? initial : best
    }

    /// Some surfaces have phase-stable attacks. Fit a convex combination
    /// of two learned contours only if every guide is repeatable and
    /// separated. A pair must beat every single and competing pair.
    func coherentRoutes(_ zones: [Zone]) -> [Int]? {
        let indices = trained(zones)
        guard valid, let shape, indices.count >= 2, indices.count == zones.filter({ !$0.cameraOnly }).count,
            indices.allSatisfy({ i in
                guard let a = zones[i].acoustic, let u = a.shapeSpread, u < 0.06, let x = a.shape else {
                    return false
                }
                return indices.allSatisfy { j in
                    guard i != j else { return true }
                    guard let b = zones[j].acoustic, let v = b.shapeSpread, let y = b.shape else { return false }
                    return Self.distance(x, y) > max(0.25, 4 * (u + v))
                }
            })
        else { return nil }
        let singles = indices.map { ($0, Self.distance(shape, zones[$0].acoustic!.shape!)) }.sorted {
            $0.1 < $1.1
        }
        let single = singles[0].1
        if single < 0.03 { return [singles[0].0] }
        var best = Float.infinity
        var runnerUp = Float.infinity
        var winner = [Int]()
        for (k, i) in indices.enumerated() {
            let a = zones[i].acoustic!.shape!
            for j in indices.dropFirst(k + 1) {
                let b = zones[j].acoustic!.shape!
                let separation = Self.distance(a, b)
                var projection: Float = 0
                for n in shape.indices { projection += (shape[n] - a[n]) * (b[n] - a[n]) }
                let mix = projection / separation
                guard (0.13...0.87).contains(mix) else { continue }
                let error = Self.distance(shape, a) - projection * mix
                if error < best {
                    runnerUp = best
                    best = error
                    winner = mix > 0.5 ? [j, i] : [i, j]
                } else {
                    runnerUp = min(runnerUp, error)
                }
            }
        }
        guard best < 0.12, best < single * 0.44, best < runnerUp * 0.60 else {
            return single < 0.12 && single < singles[1].1 * 0.45 ? [singles[0].0] : nil
        }
        return winner
    }

}

extension Setup {
    public var learnedSurfaces: Int { zones.filter { !$0.cameraOnly && $0.acoustic != nil }.count }
}

/// Physical approximation for the independent acoustic benchmark. Every
/// strike excites several damped modes, short friction noise, and one early
/// room reflection. No video, instrument samples or files are accepted.
public enum ModalImpacts {
    public static let names = ["Wood", "Book", "Foam", "Metal"]
    public static func render(surface: Int, seed: UInt32, rate: Double = 48000) -> [Float] {
        let modes = [
            [244, 610, 1240, 2270], [360, 720, 1440, 1750], [116, 215, 450, 820], [625, 1510, 2960, 4100],
        ]
        let damping = [205.0, 420, 710, 84]
        var state = seed &* 747_796_405 &+ 2_891_336_453
        func random() -> Double {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Double(state) / Double(UInt32.max)
        }
        let level = 0.12 + random() * 0.72
        let contact = 0.6 + random() * 0.8
        let decay = damping[surface] * (0.8 + 0.4 * random())
        let frequencies = modes[surface].map { Double($0) * (0.93 + 0.14 * random()) }
        let gains = (0..<4).map { (0.6 + random() * 0.8) * pow(0.62, Double($0)) * pow(contact, Double($0)) }
        let delay = Int(rate * (0.001 + random() * 0.003))
        let reflection = random() * 0.25
        var pcm = [Float]()
        for frame in 0..<Int(0.012 * rate) {
            let t = Double(frame) / rate
            var value = (random() - 0.5) * 0.55 * exp(-1900 * t)
            for i in 0..<4 {
                value +=
                    gains[i] * cos(2 * Double.pi * frequencies[i] * t) * exp(-decay * (1 + 0.32 * Double(i)) * t)
            }
            var sample = Float(level * value / 4 + (random() - 0.5) * 0.004)
            if frame >= delay { sample += Float(reflection) * pcm[frame - delay] }
            pcm.append(sample)
        }
        return pcm
    }
}

extension Setup {
    /// Used by the opt-in live path and the separate real-microphone benchmark.
    /// An uncertain impact leaves the camera decision, including silence, intact.
    public func surfaceRoutes(focus: Focus, signature: SurfaceSignature?) -> [Int] {
        guard useSurfaceAudio == true, !focus.directContact, focus.zones.count <= 1, let signature,
            focus.zones.allSatisfy({ zones.indices.contains($0) && !zones[$0].cameraOnly && zones[$0].acoustic != nil })
        else { return focus.zones }
        if let match = signature.coherentRoutes(zones) { return match }
        if let route = signature.combine(focus, zones: zones) { return [route] }
        return signature.classify(zones).map { [$0] } ?? focus.zones
    }
    public func surfaceRoutes(visual: [Int], signature: SurfaceSignature?) -> [Int] {
        surfaceRoutes(focus: Focus(visual), signature: signature)
    }
}
