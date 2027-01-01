import DrumDSP
import Foundation

/// A camera choice. A longer motion comparison may straddle two mic
/// attacks, so keep the original short-motion choice until the crossing.
public struct Focus: Equatable {
    public let zones: [Int]
    /// The live two-pad trial must distinguish two frames that play the
    /// same pad but would have played different pads at ordinary timing.
    let originalPairZone: Int?
    /// A compact foreground contact is stronger than a conflicting timbre.
    let directContact: Bool
    /// Relative support for other guided locations, available to the
    /// opt-in attack classifier on the control queue.
    let evidence: [Int: Float]
    struct Rebound: Equatable {
        let start: Double
        let fallback: Int
        let evidence: [Int: Float]
        var originalPairZone: Int?
        var returning = false
    }
    let rebound: Rebound?
    init(_ visual: [Int], directContact: Bool = false, evidence: [Int: Float] = [:],
         originalPairZone: Int? = nil, rebound: Rebound? = nil) {
        zones = Array(visual.prefix(3))
        self.originalPairZone = originalPairZone
        self.directContact = directContact
        self.evidence = evidence
        self.rebound = rebound
    }
    func atOnset(previous: Double, current: Double) -> Focus {
        guard let rebound, cd_preferShortMotion(previous, current, rebound.start, rebound.returning)
        else { return self }
        return Focus([rebound.fallback], evidence: rebound.evidence, originalPairZone: rebound.originalPairZone)
    }
    public func filter(_ include: (Int) -> Bool) -> Focus {
        let retained = zones.filter(include)
        return Focus(retained, directContact: directContact, evidence: evidence.filter { include($0.key) },
                     originalPairZone: retained == zones ? originalPairZone : nil,
                     rebound: rebound.flatMap { retained == zones && include($0.fallback) ? $0 : nil })
    }
}

public enum VisionModel: String, CaseIterable, Sendable {
    case automatic, round6, forecast, round5, round4, limbs, guided
    /// The Round 2 camera's pre-audio proposal.
    case regional
    /// Regional flow with a causal visual repetition predictor.
    case flow
    /// Shared learned scoring on short per-zone motion histories.
    case temporal
    /// Regularized per-pad decisions selected in blocked dev folds.
    case boosted
    /// Conservative regional proposal with visual tip repetition for late frames.
    case conservative
}

/// Time-sample motion on the camera clock. Dropped frames repeat the last
/// available measurement. Never interpolate across the current capture.
struct VisualHistory {
    struct Contact { let zone, strike: Double }
    private var samples: [(time: Double, descriptors: [[Double]])] = []
    mutating func classify(_ descriptors: [[Double]], time: Double, lead: Double) -> [Contact] {
        if time <= (samples.last?.time ?? -.infinity) { samples.removeAll() }
        samples.append((time, descriptors))
        samples.removeAll { time - $0.time > 0.25 }
        let windows = ContactWeights.offsets.map { offset in
            let t = time - Double(offset) / 60
            return (samples.last { $0.time <= t + 1e-6 } ?? samples[0]).descriptors
        }
        return descriptors.indices.map { index in
            var features = [descriptors[index][0], min(1.125, max(0, lead) / 0.08)]
            for window in windows { features.append(contentsOf: window[index].dropFirst()) }
            return contact(features)
        }
    }

    private func contact(_ features: [Double]) -> Contact {
        typealias W = ContactWeights
        var hidden = W.bias
        for i in features.indices {
            let x = max(-4, min(4, (features[i] - W.mean[i]) * W.scale[i]))
            for j in 0..<W.hidden { hidden[j] += x * W.input[i * W.hidden + j] }
        }
        var zone = W.intercept[0]
        var strike = W.intercept[1]
        for j in 0..<W.hidden {
            let h = tanh(hidden[j])
            zone += h * W.output[j * 2]
            strike += h * W.output[j * 2 + 1]
        }
        return Contact(zone: 1 / (1 + exp(-zone)), strike: 1 / (1 + exp(-strike)))
    }
}

/// Correlate compact tip tracks in *video time*, independently of mic
/// events. Never feed the extrapolated result back into the history.
struct Repetition {
    private var frames: [(time: Double, tip: Int)] = []
    mutating func project(_ tips: [Int], at now: Double, lag: Double) -> Int? {
        if let last = frames.last, now <= last.time || now - last.time > 0.060 { frames.removeAll() }
        frames.append((now, tips.count == 1 ? tips[0] : -1))
        frames.removeAll { now - $0.time > 1.1 }
        guard (0.025...0.1).contains(lag), frames.count > 14 else { return nil }
        let n = frames.count
        let dt = (now - frames[0].time) / Double(n - 1)
        guard dt > 0.003 && dt < 0.04 else { return nil }
        let window = Int((0.23 / dt).rounded())
        let advance = Int((lag / dt).rounded())
        let start = max(advance + 2, Int(0.12 / dt))
        guard start + window < n else { return nil }
        let recent = frames.suffix(window).filter { $0.tip >= 0 }
        guard recent.count * 2 >= window else { return nil }
        if let first = recent.first, recent.allSatisfy({ $0.tip == first.tip }) { return first.tip }

        var best = 0.72
        var next: Int?
        for period in start...min(n - window, Int(0.8 / dt)) {
            var matches = 0
            var active = 0
            for i in n - window..<n {
                let a = frames[i].tip
                let b = frames[i - period].tip
                if a >= 0 || b >= 0 { active += 1 }
                if a >= 0 && a == b { matches += 1 }
            }
            let score = Double(matches) / Double(max(1, active))
            let i = n - 1 - period + advance
            let tip = frames[i].tip
            if score > best, tip >= 0 {
                best = score
                next = tip
            }
        }
        return next
    }
}
