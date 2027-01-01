import CouchDrumsCore
import Foundation

/// Deterministic delivery schedules for paired two-pad replays. Dropping a
/// picture removes its pixels as well as its timestamp. Never retime the mic.
enum DeliveryPattern: String {
    case constant, jitter, skip, stall, step

    private func schedule(_ input: Replay, ms: Int, phase: Int, guideEnd: Double) throws -> Replay {
        let jitter = [1, -3, 5, 8, -7, 6, -1, 0, 4, -8, -2, 7, -6, 2, -4, 3, -5]
        var session = input.session
        session.frameTimes = []
        var arrivals = [Double]()
        let area = session.width * session.height
        var kept = Data()
        for (i, t) in input.session.frameTimes.enumerated() {
            let n = i + phase
            if self == .skip, n % 15 == 7 { continue }
            var delay = ms
            if self != .constant { delay += jitter[n % jitter.count] }
            if self == .stall, n % 40 == 13 { delay += 55 }
            if self == .step, t > guideEnd + 0.05 { delay += 40 }
            let arrival = max(t + Double(max(0, delay)) / 1000, (arrivals.last ?? -1) + 0.001)
            arrivals.append(arrival)
            session.frameTimes.append(t)
            if self == .skip { kept.append(input.frames[(i * area)..<((i + 1) * area)]) }
        }
        session.frameArrivals = arrivals
        return try Replay(session: session, frames: self == .skip ? kept : input.frames, mic: input.mic)
    }

    func replay(at folder: URL, phase: Int, quantum: Int) throws {
        let data = try Data(contentsOf: folder.appendingPathComponent("scene.json"))
        let scene = try JSONDecoder().decode(LimbScene.self, from: data)
        let input = try scene.decode(at: folder)
        guard PairTimingTrial.supports(input.session.setup), let guideEnd = scene.guide.map(\.time).max(),
            Set(scene.labels.map(\.time)).count == scene.labels.count
        else { throw BenchError.invalid }
        var pipeline = Evaluation()
        pipeline.quantum = quantum
        // As in multi-limb, the uncalibrated detector supplies crossings
        // before the learned strike floor becomes available.
        let onsets = try pipeline.run(input).onsets.filter { $0 + 0.005 < scene.cut }
        let span = scene.cut..<(Double(input.mic.count) / scene.rate)
        for ms in [0, 30, 50, 80] {
            var take = try schedule(input, ms: ms, phase: phase, guideEnd: guideEnd)
            var prompts = [(Int, Double)]()
            let arrivals = take.session.frameArrivals
            let (accepted, sounds) = try learnFromSingles(
                &take, dev: scene.guide.map(\.hit), onsets: onsets, lag: 0, arrivals: arrivals
            ) { prompts.append(($0, $1)) }
            let trial = try pipeline.run(take)
            func route(_ timing: PairReplay.Timing) throws -> PairReplay {
                try PairReplay(trial, input: take, prompts: prompts, delay: 0, span: span, timing: timing)
            }
            let fixed = try route(.guide)
            let age = try route(.age(fps: scene.fps))
            let alternatives = try (1...3).map { try route(.unconditional($0)) }
            let targets = scene.labels.map(\.hit)
            let notes = trial.hits.filter { span.contains($0.time) }
            let before = Score(reference: targets, predicted: notes)
            try compareSurfaces(trial, take: take, sounds: sounds, visual: before, span: span, ms: ms)
            let baseline = Score(reference: targets, predicted: fixed.test)
            var result = try fixed.report(against: before)
            for (key, value) in try age.report(against: baseline) where ["corrected", "fixed", "spoiled"].contains(key) {
                result["age_" + key] = value
            }
            result["age_changed"] = zip(fixed.test, age.test).filter { $0.zone != $1.zone }.count
            for (i, candidate) in alternatives.enumerated() {
                let report = try candidate.report(against: before)
                result["always_\(i + 1)"] = report["corrected"]
            }
            let inputFields: [String: Any] = [
                "scene": scene.name, "quantum": quantum, "lag_ms": ms, "pattern": rawValue, "phase": phase,
                "accepted": accepted.map(String.init).joined(separator: "|"), "expected": before.expected,
                "emitted": before.detected, "matched": before.matched, "original": before.correctZone,
                "dropped": input.session.frameTimes.count - take.session.frameTimes.count,
                "changed_offset": age.changedOffset, "fallback": age.fallback,
            ]
            result.merge(inputFields) { _, latest in latest }
            // Optional local traces let two versions be compared note by
            // note. No recording or per-contact data enters the ledgers.
            if let directory = ProcessInfo.processInfo.environment["COUCH_TRACE"] {
                let path = URL(fileURLWithPath: directory).appendingPathComponent("delivery-\(ms).json")
                try JSONEncoder().encode([notes, fixed.test]).write(to: path)
            }
            let line = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)
            print(String(decoding: line, as: UTF8.self))
        }
    }
}
