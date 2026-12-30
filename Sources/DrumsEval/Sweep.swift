import CouchDrumsCore
import Foundation

// Pre-roll across the cut is causal. For a dev run the decoder itself ends
// at the cut. Reuse each decoded replay for all independent tracker runs.
func sweep(_ data: Replay, pipeline: Evaluation, split: ChronologicalSplit?, parts: [ChronologicalSplit.Part])
    throws
{
    let labels = data.session.labels
    var pipeline = pipeline
    pipeline.useArrivalTimes = false
    let calibrated = args.contains("--visual-guide")
    if calibrated && (split == nil || !args.contains("--r7") || data.session.setup.useSurfaceAudio == true) {
        throw BenchError.invalid
    }
    let r7 = args.contains("--r7")
    let r6 = args.contains("--r6")
    let r5 = args.contains("--r5")
    let profiles = try option("--profiles").map {
        try JSONDecoder().decode([[String: [Float]]].self, from: Data(contentsOf: URL(fileURLWithPath: $0)))
    }
    if profiles != nil && (split == nil || profiles?.count != 4) { throw BenchError.invalid }
    let models: [VisionModel] =
        r7
        ? [.selected]
        : r6
            ? [.round5, .forecast, .round6]
            : r5
                ? [.round4, .limbs, .automatic] + (profiles == nil ? [] : [.guided])
                : VisionModel.allCases.filter { $0 != .guided }
    var raw: [Double]?
    for model in models {
        pipeline.model = model
        for (bin, ms) in [0, 30, 50, 80].enumerated() {
            var take = data
            var accepted = [Int]()
            if calibrated, let split {
                take.session.labels = []
                if raw == nil { raw = try pipeline.run(take).onsets }
                accepted = try couchGuide(
                    &take, dev: split.select(labels, .dev),
                    onsets: raw!.filter { $0 < split.boundary }, lag: Double(ms) / 1000)
            }
            if model == .guided, let profiles {
                for (i, zone) in data.session.setup.zones.enumerated() {
                    if let example = profiles[bin][zone.id] {
                        guard let profile = VisualProfile(examples: [example]) else { throw BenchError.invalid }
                        take.session.setup.zones[i].visual = profile
                    }
                }
            }
            pipeline.delay = Double(ms) / 1000
            for prediction in ((r5 || r6 || r7) ? [true] : [false, true]) {
                if args.contains("--blocks") && (!prediction || ms == 0) { continue }
                pipeline.predict = prediction
                let trial = try pipeline.run(take)
                if let raw, raw != trial.onsets { throw BenchError.invalid }
                raw = trial.onsets
                for part in parts {
                    let score =
                        split?.score(part, reference: labels, predicted: trial.hits)
                        ?? Score(reference: labels, predicted: trial.hits)
                    if args.contains("--blocks") {
                        guard let split, part == .validation, let end = data.session.frameTimes.last else {
                            throw BenchError.invalid
                        }
                        blocks(score, pipeline: pipeline, start: split.boundary, end: end)
                    } else {
                        let times = Set(labels.map(\.time)).map { Hit($0, "", 0) }
                        let predicted = trial.onsets.map { Hit($0, "", 0) }
                        let onset =
                            split?.score(part, reference: times, predicted: predicted)
                            ?? Score(reference: times, predicted: predicted)
                        row(take, pipeline, part, score, trial, onset, accepted)
                    }
                }
            }
        }
    }
}

let header =
    "scene,split,trigger,quantum,model,lag_ms,predict,expected,detected,matched,correct,zoned_precision,zoned_recall,precision,recall,f1,zone,zoned_f1,velocity_mae,complete,chords,pairs,triples,leftKick,rightKick,snare,rackTom,floorTom,hiHat,ride,crash1,crash2,macro,minimum,completion,raw_onsets,onset_f1,gate_failures,video_p50_ms,video_p95_ms,audio_p95_ms,lookahead_ms,default_model,surface_audio,retrigger_ms,accepted,visual_profiles,audio_profiles,groups,onsets_matched"

private func row(
    _ data: Replay, _ pipeline: Evaluation, _ part: ChronologicalSplit.Part, _ score: Score, _ trial: Trial,
    _ onset: Score, _ accepted: [Int]
) {
    func quantile(_ values: [Double], _ q: Double) -> Double {
        values.isEmpty ? 0 : values.sorted()[Int((Double(values.count - 1) * q).rounded())] * 1000
    }
    let counts = score.chords()
    let info = [
        data.session.source, part.rawValue, data.session.setup.trigger.rawValue, String(pipeline.quantum),
        pipeline.model.rawValue, String(Int((pipeline.delay * 1000).rounded())), pipeline.predict ? "1" : "0",
    ]
    let totals = [score.expected, score.detected, score.matched, score.correctZone].map(String.init)
    func decimals(_ x: Double) -> String { String(format: "%.6f", x) }
    let metrics = [
        score.zonedPrecision, score.zonedRecall, score.precision, score.recall, score.f1, score.accuracy,
        score.zonedF1, score.velocityMAE,
    ].map(
        decimals)
    let chords = [counts.complete, counts.total, score.chords(size: 2).complete, score.chords(size: 3).complete]
        .map(String.init)
    var detail = Instrument.allCases.map { score.detail($0.rawValue) }
    detail += [
        decimals(score.macro), decimals(score.minimum), score.completion.map(decimals) ?? "",
        String(onset.detected), decimals(onset.f1), score.gateFailures.joined(separator: "|"),
    ]
    let costs = [
        quantile(trial.videoCosts, 0.5), quantile(trial.videoCosts, 0.95), quantile(trial.audioCosts, 0.95),
    ].map(decimals)
    let setup = data.session.setup
    let settings = [
        decimals(setup.lookAhead * 1000), VisionModel.selected.rawValue,
        setup.useSurfaceAudio == true ? "1" : "0", decimals(setup.guardSeconds * 1000),
        accepted.map(String.init).joined(separator: "|"),
        String(setup.zones.filter { $0.visual?.isScene == true }.count),
        String(setup.learnedSurfaces), String(onset.expected), String(onset.matched),
    ]
    let fields = info + totals + metrics + chords + detail + costs + settings
    print(fields.joined(separator: ","))
}

/// Preserve the original matching across block edges. Count each assignment
/// with its reference, and each unmatched extra with its own timestamp.
private func blocks(_ score: Score, pipeline: Evaluation, start: Double, end: Double) {
    let count = max(1, Int(ceil((end - start) / 2)))
    var totals = Array(repeating: (expected: 0, detected: 0, correct: 0), count: count)
    func bin(_ time: Double) -> Int { min(count - 1, max(0, Int((time - start) / 2))) }
    for (reference, prediction) in score.pairs {
        let i = bin(reference.time)
        totals[i].expected += 1
        if let prediction {
            totals[i].detected += 1
            if reference.zone == prediction.zone { totals[i].correct += 1 }
        }
    }
    for hit in score.extras { totals[bin(hit.time)].detected += 1 }
    for (i, row) in totals.enumerated() {
        let ms = Int((pipeline.delay * 1000).rounded())
        print("\(pipeline.model.rawValue),\(ms),\(i),\(row.expected),\(row.detected),\(row.correct)")
    }
}

// The clip contains no prompted calibration take. Use only isolated,
// labelled prefix opportunities as prompts. No waveform or velocity is
// passed into this path. Unfinished guides stay cold, including rare pads.
private func couchGuide(_ take: inout Replay, dev: [Hit], onsets: [Double], lag: Double) throws -> [Int] {
    let groups = Dictionary(grouping: dev, by: \.time)
    let setup = take.session.setup
    guard setup.learnedSurfaces == 0, setup.lookAhead == 0 else { throw BenchError.invalid }
    let camera = LiveAnalyzer(setup)
    var guides = setup.zones.map { _ in SurfaceGuide() }
    var frame = 0
    var used = Set<Double>()
    for t in onsets {
        guard let mark = groups.keys.min(by: { (abs($0 - t), $0) < (abs($1 - t), $1) }),
            abs(mark - t) <= 0.035, let hits = groups[mark], hits.count == 1,
            let i = setup.zones.firstIndex(where: { $0.id == hits[0].zone }),
            !guides[i].complete, used.insert(mark).inserted
        else { continue }
        camera.collect(i)
        while frame < take.session.frameTimes.count {
            let arrived = take.session.frameTimes[frame] + lag
            if arrived > t { break }
            _ = camera.analyze(take.frame(frame), arrival: arrived)
            frame += 1
        }
        guides[i].observe(time: t, signature: nil, vector: camera.example(at: t))
    }
    for i in guides.indices { guides[i].apply(to: &take.session.setup.zones[i]) }
    guard take.session.setup.learnedSurfaces == 0 else { throw BenchError.invalid }
    return guides.map(\.count)
}
