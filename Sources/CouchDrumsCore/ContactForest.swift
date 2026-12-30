import Foundation

/// Depth-three boosted trees. One classifier per forecast horizon, shared
/// across pads. Tables are initialized on the video queue, never in audio.
struct ContactForest {
    private static let rows: [[Double]] = MotionWeights.raw.split(separator: "\n").map {
        $0.split(separator: " ").compactMap { Double($0) }
    }
    private var history: [(time: Double, features: [[Double]])] = []

    static func features(_ frame: [[Double]]) -> [[Double]] {
        let high = frame.map { $0[2] }.max() ?? 0
        return frame.map { row in
            var x = Array(row[1...7])
            x.append(contentsOf: [row[2] * row[3], abs(row[3]), row[2] - high])
            x.append(contentsOf: row[1...6].map { row[0] * $0 })
            x.append(contentsOf: row[8...15])
            return x
        }
    }

    static func probability(_ x: [Double], horizon: Int) -> Double {
        let start = horizon * MotionWeights.count
        var logit = -1.6
        for row in rows[start..<(start + MotionWeights.count)] {
            var node = 0
            for _ in 0..<3 {
                let comparison = x[Int(row[2 * node])] <= row[2 * node + 1]
                node = node * 2 + (comparison ? 1 : 2)
            }
            logit += row[14 + node - 7]
        }
        return 1 / (1 + exp(-logit))
    }

    mutating func classify(_ frame: [[Double]], at time: Double, lag: Double) -> [Double] {
        if let last = history.last, time <= last.time { history.removeAll() }
        history.append((time, Self.features(frame)))
        history.removeAll { time - $0.time > 0.25 }
        let windows = MotionWeights.offsets.map { offset in
            let target = time - Double(offset) / 60
            return (history.last { $0.time <= target + 1e-6 } ?? history[0]).features
        }
        let ms = min(80, max(0, lag * 1000))
        let horizons = MotionWeights.horizons
        let upper = horizons.firstIndex { $0 >= ms } ?? horizons.count - 1
        let lower = max(0, upper - 1)
        let alpha = (ms - horizons[lower]) / max(1, horizons[upper] - horizons[lower])
        return frame.indices.map { i in
            var x = [frame[i][0]]
            for window in windows { x.append(contentsOf: window[i]) }
            if lower == upper || alpha >= 0.99999 { return Self.probability(x, horizon: upper) }
            let a = Self.probability(x, horizon: lower)
            if alpha < 0.00001 { return a }
            return a + (Self.probability(x, horizon: upper) - a) * alpha
        }
    }
}
