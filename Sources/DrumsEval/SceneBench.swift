import CouchDrumsCore
import Foundation

/// The manifest contains reviewed physical zones and *blocks* of prompts.
/// Times within a block are not supplied to either calibration or routing.
struct Recording: Decodable {
    struct Target: Decodable {
        let id: String
        let rect: [Double]
        let guide, play: [[Int]]
    }
    let name, stem, split: String
    let zones: [Target]

    func decode(_ root: String) throws -> SceneRun {
        let base = root + "/" + stem
        let rows = try String(contentsOfFile: base + "_times.txt", encoding: .utf8)
            .split(whereSeparator: \.isNewline).map { row -> Double in
                guard let first = row.split(whereSeparator: \.isWhitespace).first, let t = Double(first)
                else { throw BenchError.invalid }
                return t
            }
        let rate = 96000.0
        let bytes = try ffmpeg(base + "_mic.wav", ["-vn", "-af", "pan=mono|c0=c0", "-f", "f32le"])
        let pcm = bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let video = try ffmpeg(
            base + "_mic.mp4", ["-an", "-vf", "scale=320:180:flags=area", "-pix_fmt", "gray", "-f", "rawvideo"])
        guard !rows.isEmpty, zip(rows, rows.dropFirst()).allSatisfy({ $0 < $1 }),
            rows.last! < Double(pcm.count) / rate,
            !video.isEmpty, video.count.isMultiple(of: 57600)
        else { throw BenchError.invalid }
        var pads = [Zone]()
        var prompts = [Prompt]()
        var ranges = [Range<Double>]()
        var reference = [Hit]()
        let ends = [0.0] + zip(rows, rows.dropFirst()).map { ($0 + $1) / 2 } + [Double(pcm.count) / rate]
        var occupied = Set<Int>()
        for (i, z) in zones.enumerated() {
            guard z.rect.count == 4 else { throw BenchError.invalid }
            let x = z.rect[0]
            let y = z.rect[1]
            let w = z.rect[2]
            let h = z.rect[3]
            let instruments: [Instrument] = [.snare, .rackTom, .floorTom]
            pads.append(
                Zone(
                    id: z.id, name: z.id, instrument: instruments[i % instruments.count],
                    points: [Point(x, y), Point(x + w, y), Point(x + w, y + h), Point(x, y + h)]))
            for (training, blocks) in [(true, z.guide), (false, z.play)] {
                for block in blocks {
                    guard block.count == 2, block[0] > 0, block[1] <= rows.count, block[1] >= block[0]
                    else { throw BenchError.invalid }
                    let window = ends[block[0] - 1]..<ends[block[1]]
                    for line in block[0]...block[1] {
                        guard occupied.insert(line).inserted else { throw BenchError.invalid }
                        if !training { reference.append(Hit(rows[line - 1], z.id, 0)) }
                    }
                    if training { prompts.append(Prompt(zone: i, times: window)) } else { ranges.append(window) }
                }
            }
        }
        guard let cut = prompts.map(\.times.upperBound).max(), ranges.allSatisfy({ $0.lowerBound >= cut })
        else { throw BenchError.invalid }
        let setup = Setup(name: name, zones: pads)
        try setup.validate()
        var meta = Session(setup: setup, rate: rate)
        meta.width = 320
        meta.height = 180
        meta.frameTimes = (0..<(video.count / 57600)).map { Double($0) * 1001 / 30000 }
        let take = try Replay(session: meta, frames: video, mic: pcm)
        return SceneRun(
            name: name, split: split, prompts: prompts, reference: reference,
            ranges: ranges, training: take, play: take)
    }
}

struct Prompt {
    let zone: Int
    let times: Range<Double>
}

struct SceneRun {
    let name, split: String
    let prompts: [Prompt]
    let reference: [Hit]
    let ranges: [Range<Double>]
    let training, play: Replay

    func reviewed(_ t: Double) -> Bool { ranges.contains { $0.contains(t) } }

    static func signature(_ replay: Replay, at time: Double) -> SurfaceSignature? {
        let rate = replay.session.rate
        let start = Int((time * rate).rounded())
        let end = start + Int((0.005 * rate).rounded())
        guard start >= 0, end <= replay.mic.count else { return nil }
        var bound: Float = 0
        let setup = replay.session.setup
        if setup.bleedRejection && !replay.speaker.isEmpty {
            let delay = Int(rate * setup.bleedDelay)
            let lo = max(0, start - delay - Int(rate * 0.004))
            let hi = min(replay.speaker.count, end - delay + Int(rate * 0.004))
            if lo < hi { bound = (replay.speaker[lo..<hi].map(abs).max() ?? 0) * setup.bleedGain }
        }
        #if ROUND7
        return SurfaceSignature(samples: Array(replay.mic[start..<end]), rate: rate)
        #else
        return SurfaceSignature(samples: Array(replay.mic[start..<end]), rate: rate, monitorBound: bound)
        #endif
    }

    func learn(onsets: [Double], delay: Double, wait: Double = 0,
               didAccept: ((Int, Double) -> Void)? = nil) -> (Setup, [Int]) {
        var setup = training.session.setup
        setup.lookAhead = wait
        let camera = LiveAnalyzer(setup)
        var guides = setup.zones.map { _ in SurfaceGuide() }
        var frame = 0
        for t in onsets {
            guard let prompt = prompts.first(where: { $0.times.contains(t) }),
                !guides[prompt.zone].complete, t + 0.005 <= prompt.times.upperBound,
                let sound = Self.signature(training, at: t)
            else { continue }
            // Begin collecting before this zone's first tap. The example is
            // taken only from a frame delivered by the decision deadline.
            camera.collect(prompt.zone)
            while frame < training.session.frameTimes.count {
                let arrival = training.session.frameTimes[frame] + delay
                if arrival > t + wait { break }
                _ = camera.analyze(training.frame(frame), arrival: arrival)
                frame += 1
            }
            #if CURRENT_REPLAY
            let previous = guides[prompt.zone].count
            guides[prompt.zone].observe(time: t, signature: sound, camera: camera, deadline: t + wait)
            if guides[prompt.zone].count > previous { didAccept?(prompt.zone, t) }
            #else
            guides[prompt.zone].observe(time: t, signature: sound, vector: camera.example(at: t + wait))
            #endif
        }
        for i in guides.indices { guides[i].apply(to: &setup.zones[i]) }
        #if CURRENT_REPLAY
        reportGuide(guides, setup: setup, lag: delay)
        #endif
        return (setup, guides.map(\.count))
    }

    func assisted(_ trial: Trial, setup: Setup, within interval: Range<Double>? = nil) -> [Hit] {
        var hits = [Hit]()
        for (t, focus) in zip(trial.onsets, trial.proposals) where interval?.contains(t) ?? reviewed(t) {
            for i in setup.surfaceRoutes(focus: focus, signature: Self.signature(play, at: t)) {
                hits.append(Hit(t, setup.zones[i].id, 0))
            }
        }
        return hits
    }

    private var primaryOnly: Bool {
        ProcessInfo.processInfo.environment["COUCH_PRIMARY"] == "1"
    }

    func run(comparison: Bool = false) throws {
        for quantum in (primaryOnly ? [64] : [64, 32]) { try run(quantum: quantum, comparison: comparison) }
    }

    private func run(quantum: Int, comparison: Bool) throws {
        var detector = Evaluation()
        detector.quantum = quantum
        let guideOnsets = try detector.run(training).onsets
        let waits = !primaryOnly && comparison && quantum == 64 && split != "synthetic" ? [0, 10, 20, 30] : [0]
        for ms in (primaryOnly ? [0] : [0, 30, 50, 80]) {
            for ahead in waits {
                let wait = Double(ahead) / 1000
                let delay = Double(ms) / 1000
                var engine = Evaluation(delay: delay)
                engine.quantum = quantum
                let (setup, accepted) = learn(onsets: guideOnsets, delay: delay, wait: wait)
                var calibrated = play
                calibrated.session.setup = setup
                for i in setup.zones.indices { calibrated.session.setup.zones[i].acoustic = nil }
                guard engine.model == .selected, engine.predict, setup.lookAhead == wait,
                    setup.trigger == .fused, setup.useSurfaceAudio != true,
                    setup.zones.allSatisfy({ !$0.cameraOnly })
                else { throw BenchError.invalid }
                let vision = try engine.run(calibrated)
                var modes = [(String, [Hit], [Double])]()
                if !comparison {
                    let cold = try engine.run(play)
                    engine.model = .round6
                    let old = try engine.run(play)
                    guard old.onsets == cold.onsets else {
                        throw BenchError.invalid
                    }
                    modes += [("round6", old.hits, old.onsets), ("cold", cold.hits, cold.onsets)]
                }
                let unique = Set(reference.map(\.time)).map { Hit($0, "", 0) }
                var optIn = setup
                optIn.useSurfaceAudio = true
                // Keep identical crossing timestamps for both modes, including
                // boundary windows. Count late playback separately below.
                let routed = zip(vision.onsets, vision.proposals).flatMap { time, focus in
                    focus.zones.map { Hit(time, setup.zones[$0].id, 0) }
                }
                modes += [
                    ("vision", routed, vision.onsets), ("assisted", assisted(vision, setup: optIn), vision.onsets),
                ]
                for (mode, events, crossings) in modes {
                    let times = crossings.filter(reviewed)
                    let onset = Score(reference: unique, predicted: times.map { Hit($0, "", 0) })
                    let score = Score(reference: reference, predicted: events.filter { reviewed($0.time) })
                    if primaryOnly, mode == "vision", let directory = ProcessInfo.processInfo.environment["COUCH_TRACE"] {
                        var lines = ["kind,time,reference,prediction,crossing"]
                        for (ref, pred) in score.pairs {
                            guard let pred, pred.zone != ref.zone else { continue }
                            lines.append("zone,\(ref.time),\(ref.zone),\(pred.zone),\(pred.time)")
                        }
                        for hit in onset.extras {
                            lines.append("extra,\(hit.time),,,\(hit.time)")
                        }
                        let url = URL(fileURLWithPath: directory).appendingPathComponent(name + ".csv")
                        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
                    }
                    let chord = score.chords()
                    let meta = [
                        split, name, mode, String(ms),
                        mode == "round6" ? "round6" : VisionModel.selected.rawValue,
                        String(engine.quantum), String(Int(setup.lookAhead * 1000)),
                        String(Int((setup.guardSeconds * 1000).rounded())),
                        mode == "assisted" ? "5" : "0",
                    ]
                    let counts = [
                        score.expected, score.detected, score.matched, score.correctZone, chord.complete,
                        chord.total,
                        onset.expected, onset.detected, onset.matched,
                    ].map(String.init)
                    let rates = [
                        score.zonedPrecision, score.zonedRecall, score.macro, score.minimum, score.f1,
                        score.zonedF1,
                    ].map { String(format: "%.7f", $0) }
                    let trained = mode == "vision" || mode == "assisted"
                    let detail = [
                        setup.zones.map { $0.id + "=" + score.detail($0.id) }.joined(separator: "|"),
                        trained ? accepted.map(String.init).joined(separator: "|") : "",
                        String(trained ? setup.zones.filter { $0.visual != nil }.count : 0),
                        String(mode == "assisted" ? setup.learnedSurfaces : 0),
                    ]
                    var fields = meta + counts + rates + detail
                    if comparison {
                        let latency = max(wait, mode == "assisted" ? 0.005 : 0)
                        let playback = events.filter { reviewed($0.time) }.map {
                            Hit($0.time + latency, $0.zone, 0)
                        }
                        let played = Score(reference: reference, predicted: playback)
                        fields += [String(played.correctZone), String(played.matched)]
                    }
                    print(fields.joined(separator: ","))
                }
            }
        }
    }
}

func sceneSweep(_ part: String, root: String) throws {
    let comparison = ["fixed", "blind", "control", "home", "indoor"].contains(part)
    print(
        "split,scene,mode,lag_ms,model,quantum,lookahead_ms,retrigger_ms,attack_ms,expected,detected,matched,correct,complete,chords,groups,triggers,onsets_matched,zoned_precision,zoned_recall,macro,minimum,f1,zoned_f1,zones,accepted,visual_profiles,audio_profiles"
            + (comparison ? ",playback_correct,playback_matched" : "")
    )
    if part == "synthetic" || part == "control" {
        for variant in 0..<3 {
            let guide = try Synthetic.scene(variant, guide: true)
            let prompts = guide.session.setup.zones.indices.map { i in
                let begin = 0.27 + Double(i) * 6 * 0.36
                return Prompt(zone: i, times: begin..<(begin + 6 * 0.36))
            }
            for challenge in [false, true] {
                var take = try Synthetic.scene(variant, challenge: challenge)
                let labels = take.session.labels
                take.session.labels = []
                try SceneRun(
                    name: take.session.source, split: "synthetic", prompts: prompts, reference: labels,
                    ranges: [0..<Double.infinity], training: guide, play: take
                ).run(comparison: comparison)
            }
        }
    } else {
        guard ["dev", "sealed", "fresh", "fixed", "blind", "home", "indoor"].contains(part) else { throw BenchError.invalid }
        let paths: [String]
        switch part {
        case "fixed": paths = ["eval/scenes.json", "eval/r8/scenes.json"]
        case "blind": paths = ["eval/r9/blind.json"]
        case "home", "indoor": paths = ["eval/r10/\(part).json"]
        case "fresh": paths = ["eval/r8/scenes.json"]
        default: paths = ["eval/scenes.json"]
        }
        let records = try paths.flatMap { path in
            try JSONDecoder().decode([Recording].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        }
        let name = ProcessInfo.processInfo.environment["COUCH_SCENE"]
        let selected = records.filter {
            (part == "fixed" || part == "home" || $0.split == part) && (name == nil || name == $0.name)
        }
        guard !selected.isEmpty else { throw BenchError.invalid }
        for record in selected { try record.decode(root).run(comparison: comparison) }
    }
}
