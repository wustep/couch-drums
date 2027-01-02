import CouchDrumsCore
import Foundation

/// Only the measuring code is overlaid on the two archived packages.
func selectReplayMode(_ setup: inout Setup) throws {
    guard ensembleRequested else { return }
    #if HISTORICAL_ENGINE
    throw BenchError.invalid
    #else
    setup.ensemble = true
    #endif
}

/// Frames and microphone samples start on the same clock at t = 0. The guide
/// is a chronological prefix. No scored labels ever enter the Replay.
struct LimbScene: Decodable {
    struct Pad: Decodable {
        let id: String
        let polygon: [[Double]]
    }
    struct Mark: Decodable {
        let time: Double
        let zone: String
        var hit: Hit { Hit(time, zone, 0) }
    }
    let name: String
    let width, height: Int
    let fps, rate, cut: Double
    let zones: [Pad]
    let guide, labels: [Mark]

    func decode(at folder: URL) throws -> Replay {
        guard (16...4096).contains(width), (16...4096).contains(height),
            (1...240).contains(fps), (8000...192000).contains(rate),
            zones.count >= 2, !labels.isEmpty, cut >= 0
        else { throw BenchError.invalid }
        let pads = try zones.enumerated().map { i, pad in
            let points = try pad.polygon.map { xy -> Point in
                guard xy.count == 2 else { throw BenchError.invalid }
                return Point(xy[0], xy[1])
            }
            let instruments = Instrument.allCases
            return Zone(id: pad.id, name: pad.id, instrument: instruments[i % instruments.count], points: points)
        }
        var setup = Setup(name: name, zones: pads)
        try selectReplayMode(&setup)
        try setup.validate()
        let frames = try Data(contentsOf: folder.appendingPathComponent("frames.gray"), options: .mappedIfSafe)
        let pcm = try Data(contentsOf: folder.appendingPathComponent("mic.f32"))
        let area = width * height
        guard !frames.isEmpty, frames.count.isMultiple(of: area), pcm.count.isMultiple(of: 4)
        else { throw BenchError.invalid }
        let mic = pcm.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let end = Double(mic.count) / rate
        let ids = Set(zones.map(\.id))
        guard mic.allSatisfy(\.isFinite), cut < end,
            abs(Double(frames.count / area) / fps - end) <= max(0.1, 2 / fps),
            guide.allSatisfy({ (0..<cut).contains($0.time) && ids.contains($0.zone) }),
            labels.allSatisfy({ (cut..<end).contains($0.time) && ids.contains($0.zone) }),
            Dictionary(grouping: guide + labels, by: \.time).values.allSatisfy({
                Set($0.map(\.zone)).count == $0.count
            })
        else { throw BenchError.invalid }
        var session = Session(setup: setup, rate: rate)
        session.width = width
        session.height = height
        session.frameTimes = (0..<(frames.count / area)).map { Double($0) / fps }
        return try Replay(session: session, frames: frames, mic: mic)
    }
}

func multiLimbReplay(at folder: URL, quantum: Int) throws {
    let data = try Data(contentsOf: folder.appendingPathComponent("scene.json"))
    let scene = try JSONDecoder().decode(LimbScene.self, from: data)
    var input = try scene.decode(at: folder)
    #if CURRENT_REPLAY
    if let bump = try CameraBump.requested() { input = try bump.applied(to: input, from: scene.cut) }
    if fixedOutlines { input.session.setup.anchor = false }
    #endif
    #if CURRENT_REPLAY
    if softerGuide {
        guard sensitivityRequest.isEmpty, let level = GuideHelp.softer(than: input.session.setup.threshold) else {
            throw BenchError.invalid
        }
        input.session.setup.threshold = level
    }
    #endif
    var pipeline = Evaluation()
    pipeline.quantum = quantum
    pipeline.useArrivalTimes = false
    let onsets = try pipeline.run(input).onsets.filter { $0 + 0.005 < scene.cut }
    let end = Double(input.mic.count) / scene.rate
    let span = scene.cut..<end
    #if CURRENT_REPLAY
    let delays = bumpRequest == nil && !fixedOutlines ? [0, 30, 50, 80] : [0]
    #else
    let delays = [0, 30, 50, 80]
    #endif
    for ms in delays {
        pipeline.delay = Double(ms) / 1000
        var take = input
        var prompts = [(Int, Double)]()
        let (accepted, sounds) = try learnFromSingles(
            &take, dev: scene.guide.map(\.hit), onsets: onsets, lag: pipeline.delay) { prompts.append(($0, $1)) }
        try applyTrialSensitivity(&take.session.setup)
        #if CURRENT_REPLAY
        if settleRequest != nil, let bump = try CameraBump.requested() {
            let pads = take.session.setup.zones
            let seen = bump.moved(pads, width: scene.width, height: scene.height)
            take.session.setup.zones = settleRequest == settleFlags[0] ? pads.settled(at: seen) : pads.moved(to: seen)
        }
        #endif
        let trial = try pipeline.run(take)
        #if CURRENT_REPLAY
        let pair = try ProcessInfo.processInfo.environment["COUCH_PAIR_REPLAY"] == "1"
            ? PairReplay(trial, input: input, prompts: prompts, delay: pipeline.delay, span: span) : nil
        #endif
        let reference = scene.labels.map(\.hit)
        let groups = Dictionary(grouping: reference, by: \.time)
        let crossings = trial.onsets.filter(span.contains)
        let onset = Score(
            reference: groups.keys.map { Hit($0, "", 0) }, predicted: crossings.map { Hit($0, "", 0) })
        let notes = trial.hits.filter { span.contains($0.time) }
        let score = Score(reference: reference, predicted: notes)
        let singles = score.pairs.filter { groups[$0.reference.time]?.count == 1 }
        let singleExtras = score.extras.filter { extra in
            singles.contains { abs($0.reference.time - extra.time) <= 0.035 }
        }
        let counts = score.chords()
        let zones = take.session.setup.zones
        #if CURRENT_REPLAY
        reportAssignments(score, zones: zones, ms: ms)
        try compareSurfaces(trial, take: take, sounds: sounds, visual: score, span: span, ms: ms)
        #endif
        var result: [String: Any] = [
            "scene": scene.name, "fps": scene.fps, "lag_ms": ms,
            "accepted": accepted.map(String.init).joined(separator: "|"),
            "visual_profiles": zones.filter { $0.visual?.isScene == true }.count,
            "expected": score.expected, "detected": score.detected, "matched": score.matched,
            "correct": score.correctZone, "groups": groups.count, "triggers": crossings.count,
            "onsets_matched": onset.matched, "complete": counts.complete, "chords": counts.total,
            "singles": singles.count,
            "single_correct": singles.filter { $0.reference.zone == $0.prediction?.zone }.count,
            "single_extras": singleExtras.count,
            "zones": zones.map { $0.id + "=" + score.detail($0.id) }.joined(separator: "|"),
        ]
        #if CURRENT_REPLAY
        if let pair { result["pair"] = try pair.report(against: score) }
        #endif
        let line = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)
        print(String(decoding: line, as: UTF8.self))
        if let directory = ProcessInfo.processInfo.environment["COUCH_TRACE"] {
            let path = URL(fileURLWithPath: directory).appendingPathComponent("notes-\(ms).json")
            try JSONEncoder().encode(notes).write(to: path)
        }
    }
}
