import CouchDrumsCore
import Dispatch
import Foundation

let usage = """
    couch-drums-eval fixture MOVIE [LABELS] [--compare] [--matrix] [--pose] [--quantum N] [--delay MS] [--lookahead MS] [--camera]
    couch-drums-eval synthetic [--challenge] [--save DIRECTORY] [--compare] [--matrix] [--camera]
    couch-drums-eval session DIRECTORY [--compare] [--matrix] [--delay MS] [--lookahead MS] [--camera]
    --model regional|flow|temporal, --no-prediction, --sweep (CSV, all models and lags)
    fixture also accepts --split full|dev|heldout|all
    couch-drums-eval training MOVIE FEATURES.json
    couch-drums-eval enst AUDIO ANNOTATIONS
    couch-drums-eval latency [32]   # uses the mic and plays quiet test clicks
    """
let args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    return args[index + 1]
}
func ffmpeg(_ path: String, _ output: [String]) throws -> Data {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", path] + output + ["-"]
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0, !data.isEmpty else { throw BenchError.invalid }
    return data
}
func audio(_ path: String, limit: [String] = []) throws -> [Float] {
    try ffmpeg(path, limit + ["-map", "0:a:0", "-vn", "-ac", "1", "-ar", "48000", "-f", "f32le"])
        .withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
}
func fixture(_ path: String, labels: [Hit], before: Double? = nil, videoOnly: Bool = false) throws -> Replay {
    let limit = before.map { ["-t", String($0)] } ?? []
    let frames = try ffmpeg(
        path,
        limit + [
            "-an", "-vf", "crop=1534:718:0:0,scale=320:150:flags=area",
            "-pix_fmt", "gray", "-f", "rawvideo",
        ])
    var s = Session(setup: .couch, rate: 48000)
    s.width = 320
    s.height = 150
    s.source = "fixture"
    s.frameTimes = (0..<(frames.count / 48000)).map { Double($0) / 60 }
    s.labels = labels
    return try Replay(session: s, frames: frames, mic: videoOnly ? [] : audio(path, limit: limit))
}

func report(_ name: String, _ trial: Trial, _ reference: [Hit], audioOnly: Bool = false) {
    let score = Score(reference: reference, predicted: trial.hits)
    print("\n\(name)   \(score.detected) predictions, \(score.matched)/\(score.expected) matches ±35 ms")
    print(String(format: "P %.3f   R %.3f   F1 %.3f", score.precision, score.recall, score.f1), terminator: "   ")
    if !audioOnly {
        print(
            String(
                format: "zone %.3f   zoned F1 %.3f   velocity MAE %.1f", score.accuracy, score.zonedF1,
                score.velocityMAE))
    } else {
        print("timing only")
    }
    let signed = score.errors.reduce(0, +) / Double(max(1, score.matched))
    print("Absolute error", summarize(score.errors.map(abs)), String(format: "  bias %+.2f ms", signed * 1000))
    if !trial.videoCosts.isEmpty { print("Video/frame", summarize(trial.videoCosts)) }
    if !trial.audioCosts.isEmpty { print("Audio/buffer", summarize(trial.audioCosts)) }
    if args.contains("--matrix") && !audioOnly { printMatrix(score) }
    if !trial.poseCosts.isEmpty {
        print("Vision hand pose", summarize(trial.poseCosts), "frames with landmarks", trial.poseFrames)
    }
}
func evaluate(_ data: Replay, split: ChronologicalSplit? = nil, parts: [ChronologicalSplit.Part] = [.full]) throws
{
    var data = data
    let source = data.session.source
    let labels = data.session.labels
    let override = option("--delay").flatMap(Double.init)
    let delay = (override ?? data.session.setup.lag * 1000) / 1000
    guard delay.isFinite, (0...2).contains(delay) else { throw BenchError.invalid }
    if let ms = Double(option("--lookahead") ?? "") {
        data.session.setup.lookAhead = max(0, min(0.15, ms * 0.001))
    }
    if args.contains("--camera") { data.session.setup.trigger = .camera }
    var pipeline = Evaluation(delay: delay)
    pipeline.quantum = option("--quantum").flatMap(Int.init) ?? data.session.quantum ?? 64
    guard (1...64).contains(pipeline.quantum) else { throw BenchError.invalid }
    pipeline.useArrivalTimes = override == nil && data.session.frameArrivals != nil
    if args.contains("--sweep") {
        return try sweep(data, pipeline: pipeline, split: split, parts: parts)
    }
    if let name = option("--model") {
        guard let model = VisionModel(rawValue: name) else { throw BenchError.invalid }
        pipeline.model = model
    }
    pipeline.predict = !args.contains("--no-prediction")
    func describe(_ name: String, _ trial: Trial, _ labels: [Hit]) {
        for part in parts {
            var selected = trial
            selected.hits = split?.select(trial.hits, part) ?? trial.hits
            report(
                "\(name) · \(pipeline.model.rawValue) · \(part.rawValue)", selected,
                split?.select(labels, part) ?? labels)
        }
    }
    let timing = pipeline.useArrivalTimes ? "recorded frame arrival" : "\(Int(delay*1000)) ms camera delay"
    if !data.session.output.isEmpty {
        var original = Trial()
        original.hits = data.session.output
        describe("Recorded live output", original, labels)
    }
    let main = try pipeline.run(data)
    describe(
        "\(source) · \(data.session.setup.trigger.rawValue) · \(timing) · \(pipeline.quantum) frames", main,
        labels)
    if args.contains("--compare") {
        var other = pipeline
        other.quantum = pipeline.quantum == 32 ? 64 : 32
        describe("\(other.quantum)-frame input", try other.run(data), labels)
        if !data.speaker.isEmpty {
            var raw = pipeline
            raw.rejectBleed = false
            describe("Without speaker reference", try raw.run(data), labels)
        }
        var late = pipeline
        late.useArrivalTimes = false
        late.delay = 0.05
        late.predict = false
        describe("50 ms camera delay, no prediction", try late.run(data), labels)
        late.predict = true
        describe("50 ms camera delay, prediction", try late.run(data), labels)
        var deferred = data
        deferred.session.setup.lookAhead = 0.02
        describe("20 ms look-ahead", try pipeline.run(deferred), labels)
        data.session.setup.trigger = .camera
        describe("Camera alone", try pipeline.run(data), labels)
    }
    if args.contains("--pose") {
        data.session.setup.trigger = .fused
        pipeline.poseEvery = 10
        describe("Hybrid · Vision every 10th frame", try pipeline.run(data), labels)
    }
}

func enst(_ path: String, _ txt: String) throws {
    let lines = try String(contentsOfFile: txt, encoding: .utf8).split(whereSeparator: \.isNewline)
    // ENST onset annotations have seconds and an instrument code. A mono
    // waveform has no spatial reference, so retain every event and score timing only.
    let hits: [Hit] = lines.compactMap { line in
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.count >= 2, let t = Double(fields[0]), t >= 0 else { return nil }
        return Hit(t, String(fields[1]), 0)
    }
    guard !hits.isEmpty else { throw BenchError.invalid }
    let pcm = try audio(path)
    var detector = OnsetDetector()
    var trial = Trial()
    pcm.withUnsafeBufferPointer { ptr in
        for i in stride(from: 0, to: pcm.count, by: 64) {
            let block = UnsafeBufferPointer(rebasing: ptr[i..<min(i + 64, pcm.count)])
            let t = Double(DispatchTime.now().uptimeNanoseconds) * 1e-9
            if let event = detector.process(block, time: Double(i) / 48000, rate: 48000) {
                trial.hits.append(Hit(event.time, "", 0))
            }
            trial.audioCosts.append(Double(DispatchTime.now().uptimeNanoseconds) * 1e-9 - t)
        }
    }
    report("ENST-Drums", trial, hits, audioOnly: true)
}
do {
    if args.contains("--sweep") { print(header) }
    switch args.first {
    case "latency": try hardwareBenchmark()
    case "fixture", "training":
        guard args.count >= 2 else { throw BenchError.invalid }
        let training = args.first == "training"
        let labels =
            !training && args.count > 2 && !args[2].hasPrefix("--")
            ? args[2] : "eval/labels/couch-drums-labels.json"
        let hits = try JSONDecoder().decode([Hit].self, from: Data(contentsOf: URL(fileURLWithPath: labels)))
        let split = try ChronologicalSplit(reference: hits)
        let name = training ? "dev" : option("--split") ?? "full"
        let parts =
            name == "all"
            ? ChronologicalSplit.Part.allCases : [ChronologicalSplit.Part(rawValue: name)].compactMap { $0 }
        guard !parts.isEmpty else { throw BenchError.invalid }
        let data = try fixture(
            args[1], labels: split.select(hits, name == "dev" ? .dev : .full),
            before: name == "dev" ? split.boundary : nil, videoOnly: training)
        if training {
            guard args.count == 3 else { throw BenchError.invalid }
            try exportTraining(data, boundary: split.boundary, path: args[2])
        } else {
            try evaluate(data, split: split, parts: parts)
        }
    case "session" where args.count >= 2: try evaluate(Replay(url: URL(fileURLWithPath: args[1])))
    case "synthetic":
        for i in 0..<3 {
            let scene = try Synthetic.scene(i, challenge: args.contains("--challenge"))
            if let out = option("--save") {
                try scene.save(
                    at: URL(fileURLWithPath: out).appendingPathComponent(
                        (args.contains("--challenge") ? "chords-" : "scene-") + "\(i).drumsession"))
            }
            try evaluate(scene)
        }
    case "enst" where args.count >= 3: try enst(args[1], args[2])
    case nil, "help", "--help": print(usage)
    default: throw BenchError.invalid
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
