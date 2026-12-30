import CouchDrumsCore
import Foundation

/// Independent, opt-in evaluation only. The fixture command cannot enter this
/// path. Take names and human-reviewed intervals are in eval/ROUND-6.md.
private struct ImpactTake {
    let name: String
    let materials: [String]
    let hits: [Hit]
    let pcm: [Float]
    static let rate = 96_000.0

    init(
        _ root: URL, _ name: String, materials: [String],
        select: (Int, Double, String, String) -> String?
    ) throws {
        self.name = name
        self.materials = materials
        let base = root.appendingPathComponent(name).path
        let labels = try String(contentsOfFile: base + "_times.txt", encoding: .utf8)
        var strikes = [Hit]()
        for (index, row) in labels.split(whereSeparator: \.isNewline).enumerated() {
            let fields = row.split(whereSeparator: \.isWhitespace)
            guard fields.count == 4, let time = Double(fields[0]) else { throw BenchError.invalid }
            if let pad = select(index + 1, time, String(fields[1]), String(fields[2])) {
                guard materials.contains(pad) else { throw BenchError.invalid }
                strikes.append(Hit(time, pad, 0))
            }
        }
        hits = strikes
        // Read only channel 0 of the native stereo PCM. No denoised or AAC
        // audio, gain, clipping, resampling, noise removal or normalization.
        let raw = try ffmpeg(base + "_mic.wav", ["-vn", "-af", "pan=mono|c0=c0", "-f", "f32le"])
        pcm = raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        guard let end = hits.last?.time, end < Double(pcm.count) / Self.rate else { throw BenchError.invalid }
    }

    func signature(at onset: Double) -> SurfaceSignature? {
        let start = Int((onset * Self.rate).rounded())
        guard start >= 0, start + 480 <= pcm.count else { return nil }
        return SurfaceSignature(samples: Array(pcm[start..<(start + 480)]), rate: Self.rate)
    }

    @discardableResult
    func calibration() throws -> [SurfaceSignature] {
        let trial = detectPCM(pcm, rate: Self.rate)
        let pairs = Score(reference: hits, predicted: trial.hits).pairs
        var zones = Array(Setup.desk.zones.prefix(materials.count))
        var training = Array(repeating: [SurfaceSignature](), count: materials.count)
        var tests = [(Int, SurfaceSignature?)]()
        for pair in pairs {
            let i = materials.firstIndex(of: pair.reference.zone)!
            let signature = pair.prediction.flatMap { signature(at: $0.time) }
            if training[i].count < 6 {
                if let signature { training[i].append(signature) }
            } else {
                tests.append((i, signature))
            }
        }
        for i in zones.indices {
            guard let profile = SurfaceSignature.learn(training[i]) else { throw BenchError.invalid }
            zones[i].acoustic = profile
        }
        let missed = hits.count - tests.count - 6 * zones.count
        print(name, "labels", hits.count, "calibration", 6 * zones.count, "missed before calibration", missed)
        print("Columns", materials + ["abstain", "missed"])
        for i in zones.indices {
            var counts = [Int](repeating: 0, count: zones.count + 2)
            for (expected, signature) in tests where i == expected {
                let prediction = signature?.classify(zones) ?? (signature == nil ? zones.count + 1 : zones.count)
                counts[prediction] += 1
            }
            print(materials[i], counts, "correct", counts[i], "of", counts.reduce(0, +))
        }
        return zones.compactMap(\.acoustic)
    }

    /// Supplemental same-setup comparison. Split each consecutive target run
    /// halfway between strikes 6 and 7. Include every intervening false trigger.
    func compare(_ trial: Trial, lag: Int, setup: Setup) throws {
        let runs = materials.map { id in hits.filter { $0.zone == id } }
        guard runs.allSatisfy({ $0.count > 6 }) else { throw BenchError.invalid }
        let starts = runs.map { ($0[5].time + $0[6].time) / 2 }
        let ends = [(runs[0].last!.time + runs[1][0].time) / 2, 44, 56.8]
        let intervals = zip(starts, ends).map { $0..<$1 }
        func included(_ t: Double) -> Bool { intervals.contains { $0.contains(t) } }
        let reference = hits.filter { included($0.time) }
        guard reference == runs.flatMap({ $0.dropFirst(6) }) else { throw BenchError.invalid }
        let vision = trial.hits.filter { included($0.time) }
        let groups = Dictionary(grouping: vision, by: \.time)
        var routed = [Hit]()
        for t in trial.onsets where included(t) {
            let visual = (groups[t] ?? []).compactMap { materials.firstIndex(of: $0.zone) }
            let indices = setup.surfaceRoutes(visual: visual, signature: signature(at: t))
            for i in indices { routed.append(Hit(t, setup.zones[i].id, 0)) }
        }
        for (mode, events) in [("vision", vision), ("calibrated", routed)] {
            let score = Score(reference: reference, predicted: events)
            print(
                lag, "ms", mode, "· zoned precision", score.zonedPrecision, "recall", score.zonedRecall,
                "correct", score.correctZone, "emitted", score.detected, "targets", score.expected,
                "matched", score.matched)
        }
    }
}

func greatestHits(_ root: URL) throws {
    let bins = try ImpactTake(root, "2015-09-18-04-24-32-123", materials: ["black", "panel", "blue"]) {
        row, _, _, _ in
        // Manually checked physical targets, including originally unlabeled
        // impacts. The published 'plastic' tag alone cannot distinguish bins.
        switch row {
        case 1...27: return "black"
        case 28...68: return "panel"
        case 71...84: return "blue"
        default: return nil
        }
    }
    guard bins.hits.count == 82 else { throw BenchError.invalid }
    func region(_ name: String, _ instrument: Instrument, _ x: Double, _ y: Double, _ w: Double, _ h: Double)
        -> Zone
    {
        Zone(
            id: name, name: name, instrument: instrument,
            points: [Point(x, y), Point(x + w, y), Point(x + w, y + h), Point(x, y + h)])
    }
    let setup = Setup(
        name: "Bins and panel",
        zones: [
            region("black", .snare, 0.02, 0.41, 0.60, 0.40),
            region("panel", .rackTom, 0.05, 0.03, 0.62, 0.37),
            region("blue", .floorTom, 0.72, 0.35, 0.28, 0.39),
        ])
    let path = root.appendingPathComponent(bins.name + "_mic.mp4").path
    let frames = try ffmpeg(
        path, ["-an", "-vf", "scale=320:180:flags=area", "-pix_fmt", "gray", "-f", "rawvideo"])
    var meta = Session(setup: setup, rate: ImpactTake.rate)
    meta.width = 320
    meta.height = 180
    meta.frameTimes = (0..<(frames.count / (320 * 180))).map { Double($0) * 1001 / 30000 }
    let data = try Replay(session: meta, frames: frames, mic: bins.pcm)
    // Apply review bounds to predictions as well. Retain silence and false
    // triggers between strikes. No reference times enter the tracker.
    func reviewed(_ t: Double) -> Bool { (0..<44).contains(t) || (47.4..<56.8).contains(t) }
    guard bins.hits.allSatisfy({ reviewed($0.time) }) else { throw BenchError.invalid }
    print(bins.name, "· 82 physical targets · first channel · 96 kHz · 64 frames · camera routing")
    var raw: [Double]?
    var trials = [(Int, Trial)]()
    for lag in [0, 30, 50, 80] {
        let trial = try Evaluation(delay: Double(lag) / 1000).run(data)
        if let raw, raw != trial.onsets { throw BenchError.invalid }
        raw = trial.onsets
        trials.append((lag, trial))
        let score = Score(reference: bins.hits, predicted: trial.hits.filter { reviewed($0.time) })
        print(
            lag, "ms · zoned precision", score.zonedPrecision, "recall", score.zonedRecall,
            "correct", score.correctZone, "emitted", score.detected, "matched", score.matched,
            "triggers", trial.onsets.filter(reviewed).count, "black/panel/blue", bins.materials.map(score.detail))
    }
    print("Independent acoustic calibration · first six detected per target · 5 ms from actual crossing")
    let profiles = try bins.calibration()
    try ImpactTake(root, "2015-10-02-11-26-31-178", materials: ["metal", "wood", "cloth"]) {
        _, t, material, action in
        let target = t < 31 ? "metal" : t < 48 ? "wood" : "cloth"
        return t < 71 && action == "hit" && material == target ? material : nil
    }.calibration()
    try ImpactTake(root, "2015-03-25-00-54-04", materials: ["wood", "paper"]) {
        _, t, material, action in
        let target = t < 40.4 ? "wood" : "paper"
        return t < 68.7 && action == "hit" && material == target ? material : nil
    }.calibration()
    print("Supplemental bins comparison · training intervals excluded · decisions scored at trigger time")
    var calibrated = setup
    calibrated.useSurfaceAudio = true
    for i in calibrated.zones.indices { calibrated.zones[i].acoustic = profiles[i] }
    for (lag, trial) in trials { try bins.compare(trial, lag: lag, setup: calibrated) }
}
