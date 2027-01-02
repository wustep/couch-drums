import CouchDrumsCore
import Dispatch
import Foundation

let usage = """
    couch-drums-eval fixture MOVIE [LABELS] [--compare] [--matrix] [--pose] [--quantum N] [--delay MS] [--lookahead MS] [--camera]
    couch-drums-eval synthetic [--challenge] [--save DIRECTORY] [--compare] [--matrix] [--camera]
    couch-drums-eval session DIRECTORY [--compare] [--matrix] [--delay MS] [--lookahead MS] [--camera]
    --model automatic|round6|forecast|round5|round4|limbs|regional|flow|temporal|conservative|boosted, --no-prediction, --sweep (CSV, all models and lags)
    fixture also accepts --split full|dev|validation|all
    fixture MOVIE --sweep --split validation --blocks (paired 2 s block counts)
    --sweep --r7 [--visual-guide]   # shipped automatic model, one causal row per delay
    --sweep --r7 --r9 [--starter] [--visual-guide] [--lookahead MS]   # onset and playback metrics
    --sweep --r7 --r9 --visual-guide --vary-lag   # fixed 55 ms guide, 30–80 ms varying playback frame age
    --sweep --r6   # historical visual controls
    --sweep --r5 [--profiles FILE]   # R4, limb detector, automatic and optionally six-shot calibration
    couch-drums-eval fixture MOVIE --audit OUT.csv
    couch-drums-eval landmarks MOVIE
    couch-drums-eval fields MOVIE OUT.f32
    couch-drums-eval training MOVIE FEATURES.json
    couch-drums-eval vision-trace MOVIE OUT.json
    couch-drums-eval ceiling MOVIE ROUTES.json
    couch-drums-eval tapping WEBM LABELS.json
    couch-drums-eval guided-check NEW_DIRECTORY
    couch-drums-eval pair-check NEW_DIRECTORY [--quantum 32|64]
    couch-drums-eval fast-check NEW_DIRECTORY   # generated guide and fast phrases, then the same replay as session
    couch-drums-eval enst AUDIO ANNOTATIONS [--video VIDEO]
    couch-drums-eval scenes dev|sealed|fresh|synthetic|fixed|blind|control|home|indoor|continuous [DIRECTORY]
    couch-drums-eval multi-limb DIRECTORY [--ensemble] [--quantum 32|64]   # frozen guide and scored suffix, four delays
    couch-drums-eval outlines DIRECTORY [--bump=RIGHT,DOWN] | FILM...   # where the app thinks the camera moved
    couch-drums-eval clap-timing DIRECTORY [--quantum 32|64]   # the three-clap step against automatic camera delay
    couch-drums-eval takes [FOLDER] [--kept-back]   # score every slow-and-fast take in a folder
    couch-drums-eval click-check FILE   # the speaker check on prepared 48 kHz takes
    couch-drums-eval pair-delivery DIRECTORY constant|jitter|skip|stall|step PHASE [--quantum 32|64]
    --quantum 32|64   # also available for scenes continuous, defaults to 64
    --higher-sensitivity | --lower-sensitivity   # change playback threshold only after learning the guide
    --bump=RIGHT,DOWN | --fixed-outlines | --settled   # multi-limb only. Pretend the camera was knocked
    --softer-guide   # multi-limb only. Use the more sensitive setting before learning the guide too
    --ensemble   # also available for fixture, session and scenes continuous
    couch-drums-eval greatest-hits DIRECTORY   # original Greatest Hits mic WAV and footage
    couch-drums-eval surfaces   # separate synthetic impact experiment
    couch-drums-eval sensor-check   # local Bonjour pairing and 32 quiet test hits
    couch-drums-eval latency [32] [--aggregate]   # uses the mic and plays quiet test clicks
    """
let ensembleRequested = CommandLine.arguments.dropFirst().contains("--ensemble")
let trialFlags = ["--higher-sensitivity", "--lower-sensitivity"]
let sensitivityRequest = CommandLine.arguments.dropFirst().filter { trialFlags.contains($0) }
/// Use the more sensitive setting for the guide and the playing, as the guide card offers.
let softerGuide = CommandLine.arguments.dropFirst().contains("--softer-guide")
/// Pretend the camera was knocked when the scored part starts. Pixels right and down.
let bumpRequest = CommandLine.arguments.dropFirst().first { $0.hasPrefix("--bump=") }
let fixedOutlines = CommandLine.arguments.dropFirst().contains("--fixed-outlines")
/// After the bump the player opens Outlines, which makes the shifted outlines the new home.
let settleFlags = ["--settled", "--settled-outlines-only"]
let settleRequest = CommandLine.arguments.dropFirst().first { settleFlags.contains($0) }
let args = CommandLine.arguments.dropFirst().filter {
    $0 != "--ensemble" && $0 != "--softer-guide" && !trialFlags.contains($0)
        && $0 != bumpRequest && $0 != "--fixed-outlines" && $0 != settleRequest
}

func applyTrialSensitivity(_ setup: inout Setup) throws {
    #if CURRENT_REPLAY
    guard let requested = sensitivityRequest.first else { return }
    let direction: SensitivityTrial.Direction = requested == trialFlags[0] ? .more : .less
    guard let threshold = direction.threshold(from: setup.threshold) else { throw BenchError.invalid }
    setup.threshold = threshold
    #else
    guard sensitivityRequest.isEmpty else { throw BenchError.invalid }
    #endif
}

func option(_ name: String) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    return args[index + 1]
}
/// Continuous and multi-limb use the same input block size for the
/// calibration prefix and for scoring. Preserve historical 64-frame runs.
func replayArguments(_ tail: ArraySlice<String>) throws -> (directory: String?, quantum: Int) {
    var rest = tail
    let directory = rest.first?.hasPrefix("--") == false ? rest.removeFirst() : nil
    if rest.isEmpty { return (directory, 64) }
    guard rest.count == 2, rest.first == "--quantum", let value = rest.last,
        let size = Int(value), size == 32 || size == 64
    else { throw BenchError.invalid }
    return (directory, size)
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
    if !audioOnly {
        print(
            String(
                format: "Zoned precision %.3f   zoned recall %.3f   zoned F1 %.3f   velocity MAE %.1f",
                score.zonedPrecision, score.zonedRecall, score.zonedF1, score.velocityMAE))
    } else {
        print("timing only")
    }
    print(String(format: "Timing P %.3f   R %.3f   F1 %.3f", score.precision, score.recall, score.f1))
    if !audioOnly {
        let chords = score.chords()
        print(
            String(format: "Macro %.3f · min %.3f", score.macro, score.minimum), "· chords", chords.complete, "/",
            chords.total, "· legacy thresholds", score.gateFailures)
        let names = Instrument.allCases.map(\.rawValue)
        print(
            (names + Set(score.perZone.keys).subtracting(names).sorted()).map { $0 + " " + score.detail($0) }
                .joined(separator: "  "))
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
    try selectReplayMode(&data.session.setup)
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
    if args.contains("--video") && option("--video") == nil { throw BenchError.invalid }
    let take = try ENSTRecording(
        audio: URL(fileURLWithPath: path), annotation: URL(fileURLWithPath: txt),
        video: option("--video").map { URL(fileURLWithPath: $0) })
    let hits = take.hits
    let pcm = try audio(take.audio.path)
    guard let last = hits.last, last.time <= Double(pcm.count) / 48000 + 0.035 else { throw BenchError.invalid }
    if let video = take.video {
        let sample = try ffmpeg(
            video.path,
            [
                "-map", "0:v:0", "-an", "-frames:v", "1", "-vf", "scale=16:16", "-pix_fmt", "gray", "-f",
                "rawvideo",
            ])
        guard sample.count == 256 else { throw BenchError.invalid }
        print("Decoded first video frame ·", video.lastPathComponent)
    }
    print(
        hits.count, "events ·", Set(hits.map(\.time)).count, "distinct times ·",
        Set(hits.map(\.zone)).sorted().joined(separator: ", "))
    let trial = detectPCM(pcm)
    report("ENST-Drums", trial, hits, audioOnly: true)
}
do {
    if softerGuide && args.first != "multi-limb" { throw BenchError.invalid }
    if (bumpRequest != nil || fixedOutlines) && !["multi-limb", "outlines"].contains(args.first ?? "") {
        throw BenchError.invalid
    }
    if settleRequest != nil && (bumpRequest == nil || !fixedOutlines || args.first != "multi-limb") {
        throw BenchError.invalid
    }
    if !sensitivityRequest.isEmpty {
        let supported = args.first == "multi-limb" || args.starts(with: ["scenes", "continuous"])
            || (args.first == "fixture" && args.contains("--sweep") && args.contains("--visual-guide"))
        guard supported && sensitivityRequest.count == 1 else { throw BenchError.invalid }
    }
    if ensembleRequested && !["fixture", "session", "multi-limb"].contains(args.first ?? "")
        && !args.starts(with: ["scenes", "continuous"])
    {
        throw BenchError.invalid
    }
    if args.contains("--blocks") {
        guard args.first == "fixture", args.contains("--sweep"),
            ["validation", "heldout"].contains(option("--split") ?? "")
        else {
            throw BenchError.invalid
        }
        print("model,lag_ms,block,expected,detected,correct")
    } else if args.contains("--sweep") {
        print(header)
    }
    switch args.first {
    case "scenes" where args.starts(with: ["scenes", "continuous"]):
        let options = try replayArguments(args.dropFirst(2))
        try continuousReplay(root: options.directory ?? "build/eval-media/vis-data", quantum: options.quantum)
    case "scenes" where (2...3).contains(args.count):
        let root = args.count == 3 ? args[2] : "build/eval-media/vis-data"
        try sceneSweep(args[1], root: root)
    #if CURRENT_REPLAY
    case "outlines":
        guard args.count >= 2 else { throw BenchError.invalid }
        var folder: ObjCBool = false
        if FileManager.default.fileExists(atPath: args[1], isDirectory: &folder), folder.boolValue {
            try outlineReplay(at: URL(fileURLWithPath: args[1]))
        } else {
            for film in args.dropFirst() { try filmShifts(film) }
        }
    #endif
    case "multi-limb":
        let options = try replayArguments(args.dropFirst())
        guard let folder = options.directory else { throw BenchError.invalid }
        try multiLimbReplay(at: URL(fileURLWithPath: folder), quantum: options.quantum)
    #if CURRENT_REPLAY
    case "takes":
        let folder = args.dropFirst().first { !$0.hasPrefix("--") }
        try scoreTakes(in: folder.map { URL(fileURLWithPath: $0) } ?? .documentsDirectory.appending(path: "Couch Drums"),
                       keptBack: args.contains("--kept-back"))
    case "click-check":
        guard args.count > 1 else { throw CocoaError(.fileNoSuchFile) }
        try clickCheck(args[1])
    case "clap-timing":
        let options = try replayArguments(args.dropFirst())
        guard let folder = options.directory else { throw BenchError.invalid }
        try clapTiming(at: URL(fileURLWithPath: folder), quantum: options.quantum)
    case "pair-delivery" where args.count >= 4:
        let options = try replayArguments(args.dropFirst(4))
        guard options.directory == nil, let pattern = DeliveryPattern(rawValue: args[2]),
            let phase = Int(args[3]), [0, 5, 10].contains(phase), pattern != .constant || phase == 0
        else { throw BenchError.invalid }
        try pattern.replay(at: URL(fileURLWithPath: args[1]), phase: phase, quantum: options.quantum)
    #endif
    case "greatest-hits" where args.count == 2: try greatestHits(URL(fileURLWithPath: args[1]))
    case "surfaces": try surfaceCheck()
    case "sensor-check": try sensorCheck()
    case "latency": try hardwareBenchmark()
    case "vision-trace" where args.count == 3: try exportVision(args[1], to: URL(fileURLWithPath: args[2]))
    case "ceiling" where args.count == 3: try ceiling(args[1], routes: URL(fileURLWithPath: args[2]))
    case "tapping" where args.count == 3: try tapping(args[1], labels: URL(fileURLWithPath: args[2]))
    case "fixture", "training", "landmarks", "fields":
        guard args.count >= 2 else { throw BenchError.invalid }
        let training = args.first != "fixture"
        let labels =
            !training && args.count > 2 && !args[2].hasPrefix("--")
            ? args[2] : "eval/labels/couch-drums-labels.json"
        let hits = try JSONDecoder().decode([Hit].self, from: Data(contentsOf: URL(fileURLWithPath: labels)))
        let split = try ChronologicalSplit(reference: hits)
        let requested = option("--split") ?? "full"
        let name = training ? "dev" : (requested == "heldout" ? "validation" : requested)
        let parts =
            name == "all"
            ? ChronologicalSplit.Part.allCases : [ChronologicalSplit.Part(rawValue: name)].compactMap { $0 }
        guard !parts.isEmpty else { throw BenchError.invalid }
        let data = try fixture(
            args[1], labels: split.select(hits, name == "dev" ? .dev : .full),
            before: name == "dev" ? split.boundary : nil, videoOnly: training)
        if args.first == "fields" && args.count == 3 {
            try exportFields(data, to: URL(fileURLWithPath: args[2]))
        } else if args.first == "landmarks" {
            try landmarkCheck(data)
        } else if let output = option("--audit") {
            try audit(data, split: split, output: URL(fileURLWithPath: output))
        } else if training {
            guard args.count == 3 else { throw BenchError.invalid }
            try exportTraining(data, boundary: split.boundary, path: args[2])
        } else {
            try evaluate(data, split: split, parts: parts)
        }
    #if CURRENT_REPLAY
    case "pair-check" where args.count == 2 || (args.count == 4 && args[2] == "--quantum"):
        let url = URL(fileURLWithPath: args[1])
        guard let size = Int(option("--quantum") ?? "64"), [32, 64].contains(size) else { throw BenchError.invalid }
        let taps = try Synthetic.recordPair(at: url, quantum: size)
        let replay = try Replay(url: url)
        guard let play = replay.session.playtest, play.pair?.complete == true,
              replay.session.labels.map(\.zone) == taps.map(\.zone), taps.count == 8,
              zip(taps, replay.session.labels).allSatisfy({ abs($0.time - $1.time) <= 0.0041 })
        else { throw BenchError.invalid }
        print("Generated pair · \(play.score.correct)/8 prompts correct · \(play.score.extras) extra")
        try evaluate(replay)
    case "fast-check" where args.count == 2:
        let url = URL(fileURLWithPath: args[1])
        let taps = try Synthetic.recordPhrases(at: url, quantum: 64, retry: true)
        let replay = try Replay(url: url)
        // The first attempt is one tap short, so only its repeat gets labels.
        let labels = replay.session.playtest?.phrases?.flatMap(\.notes) ?? []
        guard labels.count == 16, zip(taps.suffix(16), labels).allSatisfy({
            $0.zone == $1.zone && abs($0.time - $1.time) <= 0.005
        }) else { throw BenchError.invalid }
        try reportFastTake(replay)
    #endif
    case "guided-check" where args.count == 2:
        let url = URL(fileURLWithPath: args[1])
        let taps = try Synthetic.recordGuided(at: url)
        let replay = try Replay(url: url)
        let labels = replay.session.labels
        let observed = try Evaluation().run(replay)
        guard labels.count == 24, taps.map(\.zone) == labels.map(\.zone),
            zip(taps, labels).allSatisfy({ abs($0.time - $1.time) <= 0.0041 }),
            replay.session.output.map(\.zone) == taps.map(\.zone), observed.hits.map(\.zone) == taps.map(\.zone)
        else { throw BenchError.invalid }
        print("Verified 24 generated taps, prompt labels, scheduled notes and replay ·", url.path)
        try evaluate(replay)
    case "session" where args.count >= 2:
        let replay = try Replay(url: URL(fileURLWithPath: args[1]))
        if let play = replay.session.playtest {
            print("Playtest · \(play.score.prompts) prompts · \(play.missedQueueWrites) missed queue writes")
            #if CURRENT_REPLAY
            if let pair = play.pair {
                let status = pair.complete ? "Recorded pair" : "Partial pair"
                print("\(status) · \(play.score.correct)/\(play.score.prompts) closed prompts correct at input · " +
                      "\(play.score.extras) extra · \(pair.restHits) during rest")
                print("Replay scores below use suggested mic labels. Verify them against the recording.")
                if replay.session.setup.useSurfaceAudio == true {
                    print("Recorded notes include surface audio. Offline session replay uses camera choices.")
                }
            }
            #endif
            #if CURRENT_REPLAY
            if play.phrases != nil { try reportFastTake(replay) }
            #endif
            if play.freePlayStart != nil && play.phrases == nil { print("Unlabelled free play excluded from scoring.") }
        }
        try evaluate(replay.promptedSection())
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
