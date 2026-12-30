import DrumDSP
import Foundation

/// A camera snapshot includes the choices for every possible onset. This lets
/// a mic hit use the newest frame without waiting for Swift or for another I/O.
public struct Focus: Equatable {
    var low, body, mixed, bright: [Int]
    var age: Float = 0

    init(_ visual: [Int], age: Float = 0) {
        self.age = age
        low = visual
        body = visual
        mixed = visual
        bright = visual
    }

    public func filter(_ include: (Int) -> Bool) -> Focus {
        var result = self
        result.low = low.filter(include)
        result.body = body.filter(include)
        result.mixed = mixed.filter(include)
        result.bright = bright.filter(include)
        return result
    }

    func routes(for onset: Onset, history: inout CDPattern) -> [Int] {
        if age > 0, let i = low.first {
            var proposal = CDRoute()
            proposal.zone = Int32(i)
            return [Int(cd_predict(&history, onset.time, proposal, age).zone)]
        }
        history.count = 0
        switch Int(onset.band) {
        case CDLow: return low
        case CDBody: return body
        case CDBright: return bright
        default: return mixed
        }
    }
}

extension Instrument {
    var isMetal: Bool {
        switch self {
        case .hiHat, .ride, .crash1, .crash2: return true
        default: return false
        }
    }
}

struct Evidence {
    let zone: Int
    let instrument: Instrument
    let score: Double
    let recent: Double
    let direction: Double

    var kick: Bool { instrument.isKick }
    var metal: Bool { instrument.isMetal }
}

/// Use the physical role of the pad, independent of any remapped sample.
/// Strong isolated activity should win even on an acoustically unexpected
/// object. On crowded frames, use timbre to disambiguate moving limbs.
func resolve(_ evidence: [Evidence], anticipating: Bool) -> Focus {
    let ranked = evidence.sorted { $0.score > $1.score }
    guard let winner = ranked.first else { return Focus([]) }
    var result = Focus([winner.zone])
    let foot = ranked.first { $0.kick }
    let drum = ranked.first { !$0.kick && !$0.metal }
    let metal = ranked.filter(\.metal).max { a, b in
        let memory = anticipating ? 1.6 : 0.4
        return a.score + a.recent * memory < b.score + b.recent * memory
    }
    let snare = ranked.first { $0.instrument == .snare }
    let tom = ranked.first { !$0.kick && !$0.metal && $0.instrument != .snare }
    let loudFoot = foot.flatMap { $0.score > 0.8 && $0.direction > 0.1 ? $0 : nil }
    let ringing = metal.flatMap { max($0.score, $0.recent) > 0.48 ? $0 : nil }

    if let foot, foot.score > 0.28, foot.score > (tom?.score ?? 0) * 0.48 {
        result.low = [foot.zone]
    } else if let tom, tom.score > winner.score * 0.28 {
        result.low = [tom.zone]
    }
    if let snare, snare.score > 0.03 || snare.recent > 0.13 {
        result.body = [snare.zone]
    } else if let drum, drum.score > winner.score * 0.4 {
        result.body = [drum.zone]
    }
    if let ringing {
        result.bright = [ringing.zone]
        result.mixed = [ringing.zone]
        if let loudFoot {
            result.mixed.append(loudFoot.zone)
        } else if let snare, snare.score > 0.03 || snare.recent > 0.13 {
            result.mixed.append(snare.zone)
        }
        if let loudFoot, let snare, snare.score > 1.6,
            loudFoot.score > 1.5, ringing.score > 1.2
        {
            result.mixed.append(snare.zone)
        }
    } else if let loudFoot, let drum, drum.score > 1.2 {
        result.mixed = [loudFoot.zone, drum.zone]
    }
    return result
}
