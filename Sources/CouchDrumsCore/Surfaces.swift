import Foundation

/// Level-independent early autocorrelation and energy decay. These values
/// describe the local mic and surface together. No waveform is persisted.
public struct SurfaceSignature: Codable, Equatable, Sendable {
    let values: [Float]
    static let lags = [1, 2, 3, 5, 8, 12, 18, 24, 32, 48, 64, 80]
    static let count = lags.count + 1
    public init?(samples: [Float], rate: Double) {
        guard (16000...192000).contains(rate), samples.count >= Int((rate * 0.005).rounded()) else { return nil }
        let n = Int((rate * 0.005).rounded())
        let x = samples.prefix(n)
        let power = x.reduce(Float(0)) { $0 + $1 * $1 }
        guard power.isFinite && power > 1e-7 else { return nil }
        var a = [Float]()
        for lag in Self.lags {
            let step = max(1, Int((Double(lag) * rate / 48000).rounded()))
            var sum: Float = 0
            for i in step..<n { sum += x[i] * x[i - step] }
            a.append(sum / power)
        }
        a.append(x.suffix(n / 2).reduce(Float(0)) { $0 + $1 * $1 } / power)
        values = a
    }
    private init(_ mean: [Float]) { values = mean }
    var valid: Bool { values.count == Self.count && values.allSatisfy { (-1...1).contains($0) } }
    public static func learn(_ strikes: [Self]) -> Self? {
        guard strikes.count == 6, strikes.allSatisfy(\.valid) else { return nil }
        return Self((0..<count).map { i in strikes.reduce(Float(0)) { $0 + $1.values[i] } / 6 })
    }
    /// Abstain on ambiguous pairs, unseen materials or incomplete training.
    public func classify(_ zones: [Zone]) -> Int? {
        guard valid else { return nil }
        var best: Float = .infinity
        var second: Float = .infinity
        var selected: Int?
        for (i, z) in zones.enumerated() where !z.cameraOnly {
            guard let profile = z.acoustic, profile.valid else { continue }
            var distance: Float = 0
            for j in values.indices {
                let d = values[j] - profile.values[j]
                distance += d * d
            }
            if distance < best {
                second = best
                best = distance
                selected = i
            } else if distance < second {
                second = distance
            }
        }
        return second.isFinite && best < 0.45 && best < second * 0.67 ? selected : nil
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
    public func surfaceRoutes(visual: [Int], signature: SurfaceSignature?) -> [Int] {
        guard useSurfaceAudio == true, visual.count <= 1, let picked = signature?.classify(zones)
        else { return visual }
        return [picked]
    }
}
