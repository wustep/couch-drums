// Copied into a throwaway SwiftPM test target by eval/pair_cadence.py.
// The app's decision rules and synchronous DSP queues run without devices.
import XCTest
@testable import CouchDrumsCore

private struct Scene: Decodable {
    struct Pad: Decodable {
        let id: String
        let polygon: [[Double]]
    }
    struct Tap: Decodable {
        let time: Double
        let zone: String
    }
    let name: String
    let width, height: Int
    let fps, rate, cut: Double
    let zones: [Pad]
    let guide: [Tap] // Do not decode the expected responses in the scored suffix.

    static func load(_ folder: URL) throws -> (Scene, Replay) {
        let s = try JSONDecoder().decode(Scene.self, from: Data(contentsOf: folder.appendingPathComponent("scene.json")))
        let pads = s.zones.enumerated().map { i, z in
            Zone(id: z.id, name: z.id, instrument: Instrument.allCases[i],
                 points: z.polygon.map { Point($0[0], $0[1]) })
        }
        let kit = Setup(name: s.name, zones: pads)
        try kit.validate()
        let frames = try Data(contentsOf: folder.appendingPathComponent("frames.gray"), options: .mappedIfSafe)
        let pcm = try Data(contentsOf: folder.appendingPathComponent("mic.f32"))
        var session = Session(setup: kit, rate: s.rate)
        session.width = s.width
        session.height = s.height
        session.frameTimes = (0..<(frames.count / (s.width * s.height))).map { Double($0) / s.fps }
        let mic = pcm.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        return (s, try Replay(session: session, frames: frames, mic: mic))
    }

    // Apply the same six supervised opportunities per pad as learnFromSingles.
    // Preserve both learned sounds for the optional SurfaceTrial.
    func learn(_ take: Replay, onsets: [Double], lag: Double) throws -> (Setup, [Int]) {
        var kit = take.session.setup
        let camera = LiveAnalyzer(kit)
        var guides = kit.zones.map { _ in SurfaceGuide() }
        var frame = 0, used = Set<Double>()
        for t in onsets where t + 0.005 < cut {
            guard let mark = guide.min(by: { (abs($0.time-t), $0.time) < (abs($1.time-t), $1.time) }),
                  abs(mark.time-t) <= 0.035, let i = kit.zones.firstIndex(where: { $0.id == mark.zone }),
                  !guides[i].complete, used.insert(mark.time).inserted else { continue }
            camera.collect(i)
            while frame < take.session.frameTimes.count {
                let arrival = take.session.frameTimes[frame] + lag
                guard arrival <= t else { break }
                _ = camera.analyze(take.frame(frame), arrival: arrival)
                frame += 1
            }
            let first = Int((t * rate).rounded())
            let end = first + Int((0.005 * rate).rounded())
            let sound = SurfaceSignature(samples: Array(take.mic[first..<end]), rate: rate)
            guides[i].observe(time: t, signature: sound, camera: camera, deadline: t)
        }
        for i in guides.indices { guides[i].apply(to: &kit.zones[i]) }
        return (kit, guides.map(\.count))
    }
}

private enum Offer {
    case none, timing(PairTimingTrial), surface(SurfaceTrial)
    var name: String {
        switch self {
        case .none: return "none"
        case .timing: return "timing"
        case .surface: return "surface"
        }
    }
    var shift: Int {
        if case let .timing(trial) = self { return trial.framesBack }
        return 0
    }

    func comparison(_ take: Take, pattern: GuidedPattern, start: Double) -> PairRouteComparison? {
        switch self {
        case .none: return nil
        case .timing:
            return PairTimingComparison(pattern: pattern, played: take.played,
                                        uncorrected: take.original, elapsed: pattern.duration)
        case let .surface(trial):
            return trial.compare(pattern: pattern, played: take.played, elapsed: pattern.duration,
                                 start: start, decisions: take.decisions, input: take.input)
        }
    }

    func verdict(_ result: PairRouteComparison?) -> String {
        if case .none = self { return "none" }
        guard let result else { return "incomplete" }
        switch self {
        case .none: return "none"
        case let .timing(trial): return trial.canKeep(result) ? "keep" : "timingRejected"
        case let .surface(trial): return trial.issue(result).map { String(describing: $0) } ?? "keep"
        }
    }
}

private struct Take {
    var history = PairMotionHistory()
    var played = [Hit](), original = [Hit]()
    var decisions = [SurfaceDecision]()
    var input: MicComparison?
}

private struct Exercise {
    let setup: Setup
    let pattern: GuidedPattern
    let start, lag: Double
    let quantum: Int

    // A separate ordinary engine on every repeat exposes any difference
    // between the same-attack alternative and an actual camera-only run.
    func play(_ replay: Replay, offer: Offer, reviewing: Bool = false, active: Bool = false) throws -> (Take, Take) {
        let ordinary = DrumAudio()
        XCTAssertTrue(ordinary.configure(setup))
        let changed: DrumAudio? = offer.name == "none" ? nil : DrumAudio()
        var route = setup
        if let changed {
            if case .surface = offer { route.useSurfaceAudio = true }
            XCTAssertTrue(changed.configure(active ? route : setup))
            if case .surface = offer { changed.captureSurfaces(true) }
            #if PAIR_ADJUSTMENT_REVIEW
            if active {
                XCTAssertTrue(changed.beginPairReview(setup: route, earlierFrames: offer.shift > 0 ? offer.shift : nil,
                                                      pattern: pattern, start: start))
            }
            #endif
            if !active, case .surface = offer {
                XCTAssertTrue(changed.beginSurfaceComparison(setup: setup, pattern: pattern, start: start))
            }
        }
        var base = Take(), test = Take()
        let tracker = MotionTracker(setup)
        let rate = replay.session.rate
        let frames = replay.session.frameTimes
        let end = start + pattern.duration
        let first = Int(start * rate) / quantum * quantum
        let stop = Int(ceil(end * rate)) + 2048
        var pcm = replay.mic
        if pcm.count < stop + quantum {
            pcm += Array(repeating: 0, count: stop + quantum - pcm.count)
        }
        var frame = 0
        var left = [Float](repeating: 0, count: quantum), right = left
        func drain(_ audio: DrumAudio, to take: inout Take) {
            while let e = audio.poll() {
                XCTAssertTrue(e.mic)
                guard e.input >= start, e.input < end else { continue }
                take.played.append(Hit(e.input - start, setup.zones[e.zone].id, e.velocity))
                let old = e.originalPairZone ?? e.zone
                take.original.append(Hit(e.input - start, setup.zones[old].id, e.velocity))
            }
        }
        try pcm.withUnsafeBufferPointer { source in
            for j in stride(from: first, to: stop, by: quantum) {
                let now = Double(j) / rate
                var raw: Focus?, alternative: Focus?
                while frame < frames.count, frames[frame] + lag <= now {
                    let arrival = frames[frame] + lag
                    let motion = tracker.process(replay.frame(frame), lag: lag)
                    frame += 1
                    guard arrival >= start else { continue }
                    ordinary.observe(motion, at: arrival)
                    changed?.observe(motion, at: arrival)
                    if reviewing || offer.shift > 0 {
                        base.history.append(capture: frames[frame-1], delivery: arrival,
                                            side: motion.pairSide, reviewing: reviewing)
                    }
                    raw = motion.scene
                    if case .timing = offer {
                        alternative = base.history.route(motion.scene, at: now, framesBack: offer.shift)
                    }
                    if case .surface = offer { changed?.focus(motion.scene, at: arrival) }
                }
                let block = UnsafeBufferPointer(rebasing: source[j..<(j+quantum)])
                ordinary.simulate(block, at: now, scene: raw, left: &left, right: &right)
                drain(ordinary, to: &base)
                guard let changed else { continue }
                changed.simulate(block, at: now, scene: alternative, left: &left, right: &right)
                if case .surface = offer {
                    changed.processSurfaces(route, now: now, learning: false,
                                            compare: { test.decisions.append($0) }) { _, _ in XCTFail() }
                }
                if (active || offer.name == "surface") && test.input == nil {
                    switch changed.pollMicComparison() {
                    case .complete(let input): test.input = input
                    case .invalid: throw CocoaError(.fileReadCorruptFile)
                    case .collecting: break
                    }
                }
                drain(changed, to: &test)
            }
        }
        XCTAssertEqual(ordinary.dropped, 0)
        XCTAssertEqual(changed?.dropped ?? 0, 0)
        return (base, test)
    }

    func review(_ take: Take) -> CheckReview {
        CheckReview(pattern: pattern, responses: take.played, elapsed: pattern.duration)
    }

    func suggest(_ first: Take) -> Offer {
        if let timing = PairTimingTrial(setup: setup, pattern: pattern, responses: first.played,
                                        elapsed: pattern.duration, start: start, history: first.history) {
            return .timing(timing)
        }
        if let surface = SurfaceTrial(report: review(first), setup: setup) { return .surface(surface) }
        return .none
    }

    func score(_ input: [Replay]) throws -> [String: Any] {
        let first = try play(input[0], offer: .none, reviewing: true).0
        let offer = suggest(first)
        var row: [String: Any] = ["offer": offer.name, "frames_back": offer.shift]
        func count(_ name: String, _ result: CheckReview) {
            row[name] = result.score.correct
            row[name + "_hits"] = result.score.hits
            row[name + "_extras"] = result.score.extras
            row[name + "_rest"] = result.restHits
        }
        count("check", review(first))
        for (name, replay) in zip(["repeat", "follow"], input.dropFirst()) {
            #if PAIR_ADJUSTMENT_REVIEW
            let active = name == "follow" && row["decision"] as? String == "keep"
            #else
            let active = false
            #endif
            let (camera, candidate) = try play(replay, offer: offer, active: active)
            count(name, review(camera))
            let cmp = offer.comparison(candidate, pattern: pattern, start: start)
            // Only the confirmation performance decides what would be kept.
            if name == "repeat" { row["decision"] = offer.verdict(cmp) }
            if case .none = offer { continue }
            count(name + "_trial", review(candidate))
            if let cmp {
                XCTAssertEqual(cmp.candidate, review(candidate))
                row[name + "_alternative"] = cmp.ordinary.score.correct
                row[name + "_fixed"] = cmp.fixed
                row[name + "_spoiled"] = cmp.spoiled
                row[name + "_repeat_gain"] = cmp.repeats.candidate - cmp.repeats.ordinary
                row[name + "_switch_gain"] = cmp.switches.candidate - cmp.switches.ordinary
            }
            #if PAIR_ADJUSTMENT_REVIEW
            if active {
                var kit = setup
                if case .surface = offer { kit.useSurfaceAudio = true }
                let adjustment = try XCTUnwrap(PairAdjustment(setup: kit, earlierFrames: offer.shift > 0 ? offer.shift : nil,
                                                              pattern: pattern))
                XCTAssertTrue(candidate.input?.confirms(candidate.played) == true)
                let reviewed = try XCTUnwrap(adjustment.compare(
                    setup: kit, pattern: pattern, played: candidate.played, elapsed: pattern.duration, start: start,
                    ordinary: offer.shift > 0 ? candidate.original : [], decisions: candidate.decisions, input: candidate.input))
                XCTAssertEqual(reviewed, cmp)
                let independent = PairRouteComparison(pattern: pattern, played: candidate.played,
                                                      uncorrected: camera.played, elapsed: pattern.duration)
                XCTAssertEqual(reviewed, independent)
            }
            #endif
            // This second comparison uses a separate, simultaneous camera
            // engine. Count every discrepancy with the in-trial alternative.
            if let pair = PairRouteComparison(pattern: pattern, played: candidate.played,
                                              uncorrected: camera.played, elapsed: pattern.duration) {
                row[name + "_camera_fixed"] = pair.fixed
                row[name + "_camera_spoiled"] = pair.spoiled
                let actual = camera.played.map(\.zone)
                let shadow: [String]
                if case .surface = offer {
                    shadow = candidate.decisions.flatMap { $0.camera.map { setup.zones[$0].id } }
                } else { shadow = candidate.original.map(\.zone) }
                if shadow.count == actual.count {
                    row[name + "_disagreements"] = zip(actual, shadow).filter { $0 != $1 }.count
                }
            }
        }
        return row
    }
}

final class CadenceProbe: XCTestCase {
    func testPairedPerformances() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let roster = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: root.appendingPathComponent("jobs.json")))
        var rows = [[String: Any]]()
        for group in roster {
            let inputs = try group.map { try Scene.load(root.appendingPathComponent("inputs").appendingPathComponent($0)) }
            let (scene, check) = inputs[0]
            let zones = check.session.setup.zones
            let a = try XCTUnwrap(Int(group[0].split(separator: "-")[1])) % 2
            let pattern = try XCTUnwrap(GuidedPattern(pair: zones[a], and: zones[1-a]))
            XCTAssertEqual(pattern.prompts.map(\.zone), [a, 1-a, a, 1-a, a, a, 1-a, 1-a].map { zones[$0].id })
            XCTAssertEqual(pattern.duration, 9.9, accuracy: 1e-9)
            for q in [64, 32] {
                var pipeline = Evaluation()
                pipeline.quantum = q
                let onsets = try pipeline.run(check).onsets
                for ms in [0, 30, 50, 80] {
                    let lag = Double(ms) / 1000
                    let (kit, counts) = try scene.learn(check, onsets: onsets, lag: lag)
                    let run = Exercise(setup: kit, pattern: pattern, start: scene.cut, lag: lag, quantum: q)
                    var row = try run.score(inputs.map { $0.1 })
                    row["scene"] = scene.name
                    row["q"] = q
                    row["ms"] = ms
                    row["accepted"] = counts.map(String.init).joined(separator: "|")
                    row["profiles"] = kit.learnedSurfaces
                    rows.append(row)
                }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
        try data.write(to: root.appendingPathComponent("scores.json"), options: .atomic)
    }
}
