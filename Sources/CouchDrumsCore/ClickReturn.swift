import Foundation

/// Looks for the app's own click in what the mic heard, by its shape.
///
/// Loudness alone can't tell a click from a knock or a voice. A real return has the
/// click's shape and comes back after the same delay every time, so this asks for
/// three clicks that agree. Tuned and tested in eval/OPUS-14.md.
public struct ClickReturn {
    public static let limit = 12
    static let needed = 3, match: Float = 0.44
    /// The click that `cd_probe` plays, as the output writes it.
    static let amplitude: Float = 0.24, clickSamples = 480

    public private(set) var clicks = 0
    public private(set) var result: (delay: Double, gain: Float)?
    public var finished: Bool { result != nil || clicks >= Self.limit }

    private let rate: Double
    private let template: [Float]
    private let pool: Int
    private var heard: [[Float]] = [], strengths: [[Float]] = [], matches: [[Float]] = []

    public init(inputRate: Double, outputRate: Double) {
        rate = inputRate
        pool = max(1, Int(0.0003 * inputRate))
        let lead = Int(0.001 * inputRate), length = Int(0.0125 * inputRate)
        // Room for the filter to settle on both sides of the click.
        let pad = Int(0.01 * inputRate)
        var click = [Float](repeating: 0, count: 2 * pad + length)
        for i in 0..<(click.count - pad) {
            let k = Double(i) / inputRate * outputRate
            guard k < Double(Self.clickSamples) else { break }
            click[pad + i] = Self.amplitude * Float(sin(k * (0.21 + 0.0009 * k)) * exp(-k * 0.008))
        }
        let high = Self.highPass(click, rate: inputRate)
        let part = high[(pad - lead)..<(pad - lead + length)]
        let size = sqrt(part.reduce(0) { $0 + $1 * $1 })
        template = part.map { $0 / size }
    }

    /// Samples from one click. `offset` is the first sample's time after the click.
    public mutating func add(_ samples: [Float], offset: Double) {
        guard !finished else { return }
        // Start every capture exactly at its click, so the same delay lines up.
        let early = Int((-offset * rate).rounded())
        let samples = early > 0 ? Array(samples.dropFirst(early))
            : [Float](repeating: 0, count: -early) + samples
        guard samples.count > template.count else { return }
        clicks += 1
        let lead = Int(0.001 * rate)
        let x = [Float](repeating: 0, count: lead) + Self.highPass(samples, rate: rate)
        let count = x.count - template.count
        var strength = [Float](repeating: 0, count: count), match = strength
        var energy = [Double](repeating: 0, count: x.count + 1)
        for i in x.indices { energy[i + 1] = energy[i] + Double(x[i]) * Double(x[i]) }
        let quiet = Double(template.count) * 0.0002 * 0.0002
        x.withUnsafeBufferPointer { x in
            template.withUnsafeBufferPointer { t in
                for lag in 0..<count {
                    var sum: Float = 0
                    for k in 0..<t.count { sum += x[lag + k] * t[k] }
                    strength[lag] = abs(sum)
                    match[lag] = abs(sum) / Float(sqrt(energy[lag + t.count] - energy[lag] + quiet))
                }
            }
        }
        heard.append(samples)
        strengths.append(widened(strength))
        matches.append(widened(match))
        settle()
    }

    private mutating func settle() {
        guard clicks >= Self.needed else { return }
        let count = matches.map(\.count).min()!
        func agreed(_ curves: [[Float]], _ lag: Int) -> Float {
            curves.map { $0[lag] }.sorted(by: >)[Self.needed - 1]
        }
        var best = 0, top: Float = 0
        for lag in 0..<count {
            let value = agreed(matches, lag)
            if value > top { top = value; best = lag }
        }
        guard top >= Self.match else { return }
        // The first strong arrival beats a cleaner reflection that follows it.
        var lag = best, loudest: Float = 0
        for i in max(0, best - Int(0.03 * rate))...best where agreed(matches, i) >= 0.75 * top {
            let value = agreed(strengths, i)
            if value > loudest { loudest = value; lag = i }
        }
        // Use the clicks that matched, so one loud knock can't set the level.
        let chosen = matches.indices.sorted { matches[$0][lag] > matches[$1][lag] }.prefix(Self.needed)
        let peaks = chosen.map { i in
            heard[i][lag..<min(heard[i].count, lag + Int(0.015 * rate))].reduce(Float(0)) { max($0, abs($1)) }
        }.sorted()
        result = (Double(lag) / rate, peaks[peaks.count / 2] / Self.amplitude)
    }

    private func widened(_ values: [Float]) -> [Float] {
        values.indices.map { i in values[max(0, i - pool)...min(values.count - 1, i + pool)].max()! }
    }

    /// Second-order high-pass at 800 Hz, run both ways so nothing shifts in time.
    /// Taps on a table are mostly lower than that.
    private static func highPass(_ x: [Float], rate: Double) -> [Float] {
        let w = tan(.pi * 800 / rate), norm = 1 / (1 + 2.0.squareRoot() * w + w * w)
        let a1 = 2 * (w * w - 1) * norm, a2 = (1 - 2.0.squareRoot() * w + w * w) * norm
        func pass(_ x: [Float]) -> [Float] {
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            return x.map { sample in
                let x0 = Double(sample), y = norm * (x0 - 2 * x1 + x2) - a1 * y1 - a2 * y2
                (x2, x1, y2, y1) = (x1, x0, y1, y)
                return Float(y)
            }
        }
        return pass(pass(x).reversed()).reversed()
    }
}
