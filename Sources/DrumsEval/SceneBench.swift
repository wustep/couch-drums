import CouchDrumsCore
import Foundation

/// The manifest contains reviewed physical zones and *blocks* of prompts.
/// Times within a block are not supplied to either calibration or routing.
private struct Recording: Decodable {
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

private struct Prompt {
    let zone: Int
    let times: Range<Double>
}

private struct SceneRun {
    let name, split: String
    let prompts: [Prompt]
    let reference: [Hit]
    let ranges: [Range<Double>]
    let training, play: Replay

    func reviewed(_ t: Double) -> Bool { ranges.contains { $0.contains(t) } }

    func signature(_ replay: Replay, at time: Double) -> SurfaceSignature? {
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
        return SurfaceSignature(samples: Array(replay.mic[start..<end]), rate: rate, monitorBound: bound)
    }

    func learn(onsets: [Double], delay: Double) -> (Setup, [Int]) {
        var setup = training.session.setup
        let camera = LiveAnalyzer(setup)
        var guides = setup.zones.map { _ in SurfaceGuide() }
        var frame = 0
        for t in onsets {
            guard let prompt = prompts.first(where: { $0.times.contains(t) }),
                !guides[prompt.zone].complete, t + 0.005 <= prompt.times.upperBound,
                let sound = signature(training, at: t)
            else { continue }
            // Begin collecting before this zone's first tap. The example is
            // taken only from a frame delivered by the actual crossing.
            camera.collect(prompt.zone)
            while frame < training.session.frameTimes.count {
                let arrival = training.session.frameTimes[frame] + delay
                if arrival > t { break }
                _ = camera.analyze(training.frame(frame), arrival: arrival)
                frame += 1
            }
            guides[prompt.zone].observe(time: t, signature: sound, vector: camera.example(at: t))
        }
        for i in guides.indices { guides[i].apply(to: &setup.zones[i]) }
        return (setup, guides.map(\.count))
    }

    func assisted(_ trial: Trial, setup: Setup) -> [Hit] {
        var hits = [Hit]()
        for (t, focus) in zip(trial.onsets, trial.proposals) where reviewed(t) {
            for i in setup.surfaceRoutes(focus: focus, signature: signature(play, at: t)) {
                hits.append(Hit(t, setup.zones[i].id, 0))
            }
        }
        return hits
    }

    func run() throws {
        for quantum in [64, 32] { try run(quantum: quantum) }
    }

    private func run(quantum: Int) throws {
        var detector = Evaluation()
        detector.quantum = quantum
        let guideOnsets = try detector.run(training).onsets
        var raw: [Double]?
        for ms in [0, 30, 50, 80] {
            let delay = Double(ms) / 1000
            var engine = Evaluation(delay: delay)
            engine.quantum = quantum
            let (setup, accepted) = learn(onsets: guideOnsets, delay: delay)
            var calibrated = play
            calibrated.session.setup = setup
            for i in setup.zones.indices { calibrated.session.setup.zones[i].acoustic = nil }
            guard engine.model == .selected, engine.predict, setup.lookAhead == 0,
                setup.trigger == .fused, setup.useSurfaceAudio != true,
                setup.zones.allSatisfy({ !$0.cameraOnly })
            else { throw BenchError.invalid }
            let vision = try engine.run(calibrated)
            let cold = try engine.run(play)
            engine.model = .round6
            let old = try engine.run(play)
            guard old.onsets == cold.onsets, cold.onsets == vision.onsets, raw == nil || raw == vision.onsets
            else { throw BenchError.invalid }
            raw = vision.onsets
            let times = vision.onsets.filter(reviewed)
            let unique = Set(reference.map(\.time)).map { Hit($0, "", 0) }
            let onset = Score(reference: unique, predicted: times.map { Hit($0, "", 0) })
            var optIn = setup
            optIn.useSurfaceAudio = true
            let modes = [
                ("round6", old.hits), ("cold", cold.hits), ("vision", vision.hits),
                ("assisted", assisted(vision, setup: optIn)),
            ]
            for (mode, events) in modes {
                let score = Score(reference: reference, predicted: events.filter { reviewed($0.time) })
                let chord = score.chords()
                let meta = [
                    split, name, mode, String(ms), mode == "round6" ? "round6" : VisionModel.selected.rawValue,
                    String(engine.quantum), String(Int(setup.lookAhead * 1000)),
                    String(Int((setup.guardSeconds * 1000).rounded())),
                    mode == "assisted" ? "5" : "0",
                ]
                let counts = [
                    score.expected, score.detected, score.matched, score.correctZone, chord.complete, chord.total,
                    onset.expected, onset.detected, onset.matched,
                ].map(String.init)
                let rates = [
                    score.zonedPrecision, score.zonedRecall, score.macro, score.minimum, score.f1, score.zonedF1,
                ].map { String(format: "%.7f", $0) }
                let trained = mode == "vision" || mode == "assisted"
                let detail = [
                    setup.zones.map { $0.id + "=" + score.detail($0.id) }.joined(separator: "|"),
                    trained ? accepted.map(String.init).joined(separator: "|") : "",
                    String(trained ? setup.zones.filter { $0.visual != nil }.count : 0),
                    String(mode == "assisted" ? setup.learnedSurfaces : 0),
                ]
                print((meta + counts + rates + detail).joined(separator: ","))
            }
        }
    }
}

func sceneSweep(_ part: String, root: String) throws {
    print(
        "split,scene,mode,lag_ms,model,quantum,lookahead_ms,retrigger_ms,attack_ms,expected,detected,matched,correct,complete,chords,groups,triggers,onsets_matched,zoned_precision,zoned_recall,macro,minimum,f1,zoned_f1,zones,accepted,visual_profiles,audio_profiles"
    )
    if part == "synthetic" {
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
                    name: take.session.source, split: part, prompts: prompts, reference: labels,
                    ranges: [0..<Double.infinity], training: guide, play: take
                ).run()
            }
        }
    } else {
        guard ["dev", "sealed", "fresh"].contains(part) else { throw BenchError.invalid }
        let url = URL(fileURLWithPath: part == "fresh" ? "eval/r8/scenes.json" : "eval/scenes.json")
        let records = try JSONDecoder().decode([Recording].self, from: Data(contentsOf: url))
        let name = ProcessInfo.processInfo.environment["COUCH_SCENE"]
        let selected = records.filter { $0.split == part && (name == nil || name == $0.name) }
        guard !selected.isEmpty else { throw BenchError.invalid }
        for record in selected { try record.decode(root).run() }
    }
}
