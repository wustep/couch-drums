import CouchDrumsCore
import Foundation

/// Route export has no audio, labels or setup metadata. Inference on the
/// entire series is performed separately from scoring in eval/offline.py.
func exportVision(_ path: String, to url: URL) throws {
    let camera = try fixture(path, labels: [], videoOnly: true)
    let tracker = MotionTracker(camera.session.setup)
    tracker.model = .boosted
    var features = [[[Double]]]()
    for i in camera.session.frameTimes.indices {
        _ = tracker.process(camera.frame(i))
        if i > 0 { features.append(tracker.descriptors) }
    }
    try JSONEncoder().encode(features).write(to: url, options: .atomic)
}

func detectPCM(_ pcm: [Float], quantum: Int = 64, rate: Double = 48000) -> Trial {
    var detector = OnsetDetector()
    var trial = Trial()
    pcm.withUnsafeBufferPointer { ptr in
        for i in stride(from: 0, to: pcm.count, by: quantum) {
            let block = UnsafeBufferPointer(rebasing: ptr[i..<min(i + quantum, pcm.count)])
            let t = Double(DispatchTime.now().uptimeNanoseconds) * 1e-9
            if let event = detector.process(block, time: Double(i) / rate, rate: rate) {
                trial.hits.append(Hit(event.time, "", Calibration().velocity(event.peak)))
            }
            trial.audioCosts.append(Double(DispatchTime.now().uptimeNanoseconds) * 1e-9 - t)
        }
    }
    return trial
}

func ceiling(_ path: String, routes: URL) throws {
    let camera = try JSONDecoder().decode([[Int]].self, from: Data(contentsOf: routes))
    let pads = Setup.couch.zones
    guard camera.count == 3748,
        camera.allSatisfy({ row in
            (1...3).contains(row.count) && Set(row).count == row.count && row.allSatisfy(pads.indices.contains)
        })
    else { throw BenchError.invalid }
    let onset = try detectPCM(audio(path)).hits
    let reference = try JSONDecoder().decode(
        [Hit].self, from: Data(contentsOf: URL(fileURLWithPath: "eval/labels/couch-drums-labels.json")))
    let split = try ChronologicalSplit(reference: reference)
    for exact in [false, true] {
        // No reference member or multiplicity enters the chord decision.
        let times = exact ? Set(reference.map(\.time)).sorted() : onset.map(\.time)
        let predictions = times.flatMap { time -> [Hit] in
            let sample = time * 60
            let i = min(camera.count - 1, max(0, Int(exact ? sample.rounded() : sample.rounded(.down))))
            return camera[i].map { Hit(time, pads[$0].id, 0) }
        }
        for part in [ChronologicalSplit.Part.full, .validation] {
            let score = split.score(part, reference: reference, predicted: predictions)
            let group = score.chords()
            print(
                exact ? "Ideal group times" : "Detected onsets", part.rawValue, score.correctZone, "/",
                score.matched,
                String(
                    format: "Zoned precision %.4f recall %.4f F1 %.4f · note F1 %.4f", score.zonedPrecision, score.zonedRecall,
                    score.zonedF1, score.f1),
                "chords", group.complete, "/", group.total)
            if !exact {
                let local = split.select(onset, part)
                let possible = split.select(reference, part).filter { target in
                    local.contains { abs($0.time - target.time) <= 0.035 }
                }.count
                print(
                    "Optimistic timing coverage", possible, "of", score.expected,
                    "F1 bound with clairvoyant multiplicity and precision 1",
                    2 * Double(possible) / Double(possible + score.expected))
            }
        }
    }
}

func tapping(_ path: String, labels: URL) throws {
    let range = ["-ss", "70", "-t", "40"]
    let frames = try ffmpeg(
        path, range + ["-an", "-vf", "fps=25,scale=320:180:flags=area", "-pix_fmt", "gray", "-f", "rawvideo"])
    let pcm = try audio(path, limit: range)
    guard frames.count == 1000 * 320 * 180, pcm.count == 40 * 48000 else { throw BenchError.invalid }
    let pad = Zone(
        id: "paper", name: "Paper", instrument: .snare,
        points: [Point(0, 0.42), Point(1, 0.42), Point(1, 1), Point(0, 1)])
    var meta = Session(setup: Setup(name: "Surface", zones: [pad]), rate: 48000)
    meta.width = 320
    meta.height = 180
    meta.source = "paper-taps"
    meta.frameTimes = (0..<1000).map { Double($0) / 25 }
    meta.labels = try JSONDecoder().decode([Hit].self, from: Data(contentsOf: labels))
    guard !meta.labels.isEmpty else { throw BenchError.invalid }
    for mode in [Trigger.fused, .camera] {
        meta.setup.trigger = mode
        let replay = try Replay(session: meta, frames: frames, mic: pcm)
        let result = try Evaluation().run(replay)
        report("Paper taps · " + mode.rawValue, result, meta.labels, audioOnly: true)
    }
}
