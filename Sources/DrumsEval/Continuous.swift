import CouchDrumsCore
import Foundation

/// Score the entire post-guide recording. The review ledger is only opened
/// after the live detector and both routers have finished.
func continuousReplay(root: String, quantum: Int) throws {
    let confirm = ProcessInfo.processInfo.environment["COUCH_CONFIRM"] == "1"
    let manifest = URL(fileURLWithPath: confirm ? "eval/r10/home.json" : "eval/r10/indoor.json")
    let records = try JSONDecoder().decode([Recording].self, from: Data(contentsOf: manifest))
    let name = ProcessInfo.processInfo.environment["COUCH_SCENE"]
    let eligible = try String(contentsOfFile: "eval/r11/confirmation.txt", encoding: .utf8)
        .split(whereSeparator: \.isNewline)
    let selected = records.filter {
        (!confirm || eligible.contains(Substring($0.name))) && (name == nil || name == $0.name)
    }
    guard !selected.isEmpty else { throw BenchError.invalid }
    print("scene,span,mode,start,end,accepted,visual_profiles,audio_profiles,original,added,other,expected,detected,matched,correct,triggers,onsets_matched,physical_matched,original_matched,original_correct,playback_correct,zones")
    for record in selected {
        try record.decode(root).continuous(ledger: confirm ? "confirmation" : "review", quantum: quantum)
    }
}

extension SceneRun {
    private func additions(from file: String, in span: Range<Double>) throws -> (targets: [Hit], other: [Hit]) {
        let ledger = try String(contentsOfFile: "eval/r11/\(file).csv", encoding: .utf8)
        let ids = Set(play.session.setup.zones.map(\.id))
        var targets = [Hit]()
        var other = [Hit]()
        for row in ledger.split(whereSeparator: \.isNewline).dropFirst() {
            let fields = row.split(separator: ",", maxSplits: 4, omittingEmptySubsequences: false)
            guard fields.count == 5, let t = Double(fields[1]) else { throw BenchError.invalid }
            guard fields[0] == name else { continue }
            guard span.contains(t) else { throw BenchError.invalid }
            switch fields[2] {
            case "hit":
                let zone = String(fields[3])
                guard ids.contains(zone) else { throw BenchError.invalid }
                targets.append(Hit(t, zone, 0))
            case "other": other.append(Hit(t, "", 0))
            case "bounce", "scrape", "noise": break
            default: throw BenchError.invalid
            }
        }
        return (targets, other)
    }

    fileprivate func continuous(ledger: String, quantum: Int) throws {
        guard let cut = prompts.map(\.times.upperBound).max() else { throw BenchError.invalid }
        let full = cut..<(Double(play.mic.count) / play.session.rate)
        guard reference.allSatisfy({ full.contains($0.time) }), play.session.labels.isEmpty else {
            throw BenchError.invalid
        }
        var engine = Evaluation(delay: 0)
        engine.quantum = quantum
        engine.useArrivalTimes = false
        let raw = try engine.run(training).onsets
        #if CURRENT_REPLAY
        var examples = [(Int, Double)]()
        var (setup, accepted) = learn(onsets: raw.filter { $0 < cut }, delay: 0) { examples.append(($0, $1)) }
        #else
        var (setup, accepted) = learn(onsets: raw.filter { $0 < cut }, delay: 0)
        #endif
        try selectReplayMode(&setup)
        try applyTrialSensitivity(&setup)
        var calibrated = play
        calibrated.session.setup = setup
        for i in setup.zones.indices { calibrated.session.setup.zones[i].acoustic = nil }
        guard setup.lookAhead == 0, setup.lag == 0, setup.trigger == .fused,
            setup.useSurfaceAudio != true, setup.zones.allSatisfy({ !$0.cameraOnly })
        else { throw BenchError.invalid }
        let trial = try engine.run(calibrated)
        #if CURRENT_REPLAY
        let pair = try ProcessInfo.processInfo.environment["COUCH_PAIR_REPLAY"] == "1"
            ? PairReplay(trial, input: training, prompts: examples, delay: 0, span: full) : nil
        #endif
        var optIn = setup
        optIn.useSurfaceAudio = true
        let modes = [("vision", trial.hits), ("assisted", assisted(trial, setup: optIn, within: full))]
        let extra = try additions(from: ledger, in: full)
        var spans = [("full", full)]
        // Original demo frame numbers, inclusive start, exclusive end.
        if let first = ["room01": 1136, "room02": 540][name] {
            let frames = play.session.frameTimes
            let clip = frames[first]..<(Double(frames.count) * 1001 / 30000)
            guard clip.lowerBound >= cut, clip.upperBound >= full.upperBound else { throw BenchError.invalid }
            spans.append(("demo", clip))
        }
        for (span, interval) in spans {
            let original = reference.filter { interval.contains($0.time) }
            let refs = (reference + extra.targets).filter { interval.contains($0.time) }
            let others = extra.other.filter { interval.contains($0.time) }
            let times = trial.onsets.filter { interval.contains($0) }.map { Hit($0, "", 0) }
            let onset = Score(reference: refs, predicted: times)
            let physical = Score(reference: refs + others, predicted: times)
            for (mode, all) in modes {
                let notes = all.filter { interval.contains($0.time) }
                let score = Score(reference: refs, predicted: notes)
                #if CURRENT_REPLAY
                if mode == "vision" && span == "full" {
                    if let pair, let root = ProcessInfo.processInfo.environment["COUCH_TRACE"] {
                        let data = try JSONSerialization.data(withJSONObject: pair.report(against: score), options: .sortedKeys)
                        try data.write(to: URL(fileURLWithPath: root).appendingPathComponent(name + "-pair.json"))
                    }
                    reportAssignments(score, zones: setup.zones, ms: 0)
                    try compareSurfaces(trial, take: calibrated, sounds: setup.zones.map(\.acoustic),
                                        visual: score, span: interval, ms: 0, prefix: name + "-")
                }
                #endif
                let published = Score(reference: original, predicted: notes)
                let delay = mode == "vision" ? 0.0 : 0.005
                let played = Score(reference: refs, predicted: notes.map { Hit($0.time + delay, $0.zone, 0) })
                let fields = [name, span, mode, String(interval.lowerBound), String(interval.upperBound),
                              accepted.map(String.init).joined(separator: "|")]
                let counts = [
                    setup.zones.filter { $0.visual != nil }.count, mode == "vision" ? 0 : setup.learnedSurfaces,
                    original.count, refs.count - original.count, others.count,
                    score.expected, score.detected, score.matched, score.correctZone,
                    times.count, onset.matched, physical.matched, published.matched,
                    published.correctZone, played.correctZone,
                ]
                let detail = setup.zones.map { $0.id + "=" + score.detail($0.id) }.joined(separator: "|")
                print((fields + counts.map(String.init) + [detail]).joined(separator: ","))
                if span == "full", let dir = ProcessInfo.processInfo.environment["COUCH_TRACE"] {
                    let url = URL(fileURLWithPath: dir).appendingPathComponent(name + "-" + mode + ".json")
                    try JSONEncoder().encode(notes).write(to: url)
                }
            }
        }
    }
}
