#if CURRENT_REPLAY
import CouchDrumsCore
import Foundation

/// Replay the three-clap setup step with a scene's own guide taps.
///
/// The app fixes the camera delay at the time between a sound and the frame with
/// the most movement in the next 320 ms. Without claps it uses the delay of each
/// frame. Here the true delay is known, so both can be scored on the same playing.
/// The untimed arm stands for a camera without usable capture times, where the
/// automatic delay is zero.
/// A tap is not a clap: two hands also part afterwards.
func clapTiming(at folder: URL, quantum: Int) throws {
    let data = try Data(contentsOf: folder.appendingPathComponent("scene.json"))
    let scene = try JSONDecoder().decode(LimbScene.self, from: data)
    let input = try scene.decode(at: folder)
    var pipeline = Evaluation()
    pipeline.quantum = quantum
    let onsets = try pipeline.run(input).onsets.filter { $0 + 0.005 < scene.cut }
    let tracker = MotionTracker(input.session.setup)
    let energy = input.session.frameTimes.indices.map { tracker.process(input.frame($0)).energy }
    let end = Double(input.mic.count) / scene.rate
    for ms in [0, 30, 50, 80] {
        let delay = Double(ms) / 1000
        let arrivals = input.session.frameTimes.map { $0 + delay }
        var offsets = [Double](), last = -1.0
        for onset in onsets where onset - last > 0.55 {
            last = onset
            var peak = 1.0, seen: Double?
            for (i, at) in arrivals.enumerated() where at >= onset && at - onset < 0.32 && energy[i] > peak {
                (peak, seen) = (energy[i], at)
            }
            if let seen { offsets.append(seen - onset) }
        }
        var claps = ClapCalibration()
        for offset in offsets.prefix(3) { claps.add(audio: 0, visualArrival: offset) }
        func score(lag: Double) throws -> [Int] {
            var take = input
            take.session.frameArrivals = arrivals
            take.session.setup.lag = lag
            _ = try learnFromSingles(&take, dev: scene.guide.map(\.hit), onsets: onsets, lag: delay)
            let notes = try pipeline.run(take).hits.filter { (scene.cut..<end).contains($0.time) }
            let result = Score(reference: scene.labels.map(\.hit), predicted: notes)
            return [result.matched, result.correctZone, result.detected - result.matched]
        }
        var row: [String: Any] = [
            "scene": scene.name, "fps": scene.fps, "lag_ms": ms, "targets": scene.labels.count,
            "offsets_ms": offsets.map { ($0 * 1000).rounded() }, "auto": try score(lag: 0),
            "untimed": try score(lag: 0.0001),
        ]
        if claps.count == 3, let estimate = claps.estimate {
            row["estimate_ms"] = (estimate * 1000).rounded()
            row["claps"] = try score(lag: estimate)
        }
        let line = try JSONSerialization.data(withJSONObject: row, options: .sortedKeys)
        print(String(decoding: line, as: UTF8.self))
    }
}
#endif
