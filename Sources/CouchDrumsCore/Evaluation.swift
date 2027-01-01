import Dispatch
import DrumDSP
import Foundation

@inline(__always) private func tick() -> Double { Double(DispatchTime.now().uptimeNanoseconds) * 1e-9 }

public struct Score {
    public let expected, detected, matched, correctZone: Int
    public let errors: [Double]
    public let velocityMAE: Double
    /// Keep the exact timing assignment used for scoring available for diagnosis.
    public let pairs: [(reference: Hit, prediction: Hit?)]
    public let extras: [Hit]
    public var precision: Double { Double(matched) / Double(max(1, detected)) }
    public var recall: Double { Double(matched) / Double(max(1, expected)) }
    public var f1: Double { 2 * Double(matched) / Double(max(1, expected + detected)) }
    public var zonedPrecision: Double { Double(correctZone) / Double(max(1, detected)) }
    public var zonedRecall: Double { Double(correctZone) / Double(max(1, expected)) }
    public var accuracy: Double { Double(correctZone) / Double(max(1, matched)) }
    public var zonedF1: Double { 2 * Double(correctZone) / Double(max(1, expected + detected)) }
    public init(reference: [Hit], predicted: [Hit], tolerance: Double = 0.035) {
        expected = reference.count
        detected = predicted.count
        // Greedy nearest-time assignment without replacement. Simultaneous
        // ties prefer matching the right member of a chord.
        let refs = reference.sorted { ($0.time, $0.zone) < ($1.time, $1.zone) }
        // Resolve the time assignment before disambiguating equal-time
        // voices. An alphabetically earlier wrong voice must not consume
        // the reference of a simultaneous correct one.
        let groups = Dictionary(grouping: predicted, by: \.time)
        var used = [Int: Hit]()
        var unmatched: [Hit] = []
        var offsets = [Double]()
        var velocities = [Double]()
        var zones = 0
        for time in groups.keys.sorted() {
            let group = groups[time]!
            let available = refs.indices.filter { used[$0] == nil && abs(refs[$0].time - time) <= tolerance }
            let nearest = available.map { abs(refs[$0].time - time) }.min()
            let names = Set(available.filter { abs(refs[$0].time - time) == nearest }.map { refs[$0].zone })
            let events = group.sorted {
                (names.contains($0.zone) ? 0 : 1, $0.zone) < (names.contains($1.zone) ? 0 : 1, $1.zone)
            }
            for event in events {
                let candidates = refs.indices.filter {
                    used[$0] == nil && abs(refs[$0].time - event.time) <= tolerance
                }
                guard
                    let j = candidates.min(by: { a, b in
                        let da = abs(refs[a].time - event.time)
                        let db = abs(refs[b].time - event.time)
                        return da == db ? (refs[a].zone == event.zone && refs[b].zone != event.zone) : da < db
                    })
                else {
                    unmatched.append(event)
                    continue
                }
                used[j] = event
                offsets.append(event.time - refs[j].time)
                if event.zone == refs[j].zone { zones += 1 }
                velocities.append(abs(Double(event.velocity) - Double(refs[j].velocity)))
            }
        }
        pairs = refs.enumerated().map { ($0.element, used[$0.offset]) }
        extras = unmatched
        matched = offsets.count
        correctZone = zones
        errors = offsets
        velocityMAE = velocities.reduce(0, +) / Double(max(1, velocities.count))
    }
}

public struct Trial {
    public var onsets: [Double] = []
    public var proposals: [Focus] = []
    /// Unranked polygon votes, in capture order. Preserve ties and the
    /// initial empty frame so timing studies can replay the same stream.
    public fileprivate(set) var pairSides: [Int?] = []
    public var hits: [Hit] = []
    public var videoCosts: [Double] = []
    public var audioCosts: [Double] = []
    public var poseCosts: [Double] = []
    public var poseFrames = 0
    public init() {}
}

public struct Evaluation {
    public var delay: Double
    public var predict: Bool
    public var poseEvery: Int
    public var model = VisionModel.selected
    public var quantum = 64
    public var useArrivalTimes = true
    public var rejectBleed: Bool
    public init(delay: Double = 0, predict: Bool = true, poseEvery: Int = 0, rejectBleed: Bool = true) {
        self.delay = delay
        self.predict = predict
        self.poseEvery = poseEvery
        self.rejectBleed = rejectBleed
    }
    public func run(_ replay: Replay) throws -> Trial {
        let setup = replay.session.setup
        let rate = replay.session.rate
        var detector = OnsetDetector(setup: setup)
        let motion = MotionTracker(setup)
        motion.predict = predict
        motion.model = model
        let pose = PoseTracker()
        var trial = Trial()
        var focus = Focus([])
        var frameIndex = 0
        var hints: [Point] = []
        var onsets: [Onset] = []
        let quantum = max(1, min(self.quantum, 64))
        let monitorPCM = replay.session.speakerIsPCM == true
        let recordedSlope = !replay.slopes.isEmpty && replay.slopes.count == replay.speaker.count
        // Analyze once in camera order. Two independent cursors consume
        // these observations at block start (detection) and at crossing
        // plus look-ahead (routing). Only the router can see later frames.
        var video = [(time: Double, result: MotionResult)]()
        for frameIndex in replay.session.frameTimes.indices {
            let captured = replay.session.frameTimes[frameIndex]
            let arrival = useArrivalTimes ? replay.session.frameArrivals?[frameIndex] : nil
            let available = arrival ?? (captured + delay)
            let age = arrival != nil && setup.lag > 0 ? setup.lag : available - captured
            let start = tick()
            let frame = replay.frame(frameIndex)
            if poseEvery > 0 && frameIndex % poseEvery == 0 {
                let t = tick()
                hints = try pose.tips(in: frame)
                trial.poseCosts.append(tick() - t)
                if !hints.isEmpty { trial.poseFrames += 1 }
            }
            let result = motion.process(frame, lag: max(0, age - setup.lookAhead), pose: hints)
            if setup.zones.count == 2 { trial.pairSides.append(result.pairSide) }
            video.append((available, result))
            trial.videoCosts.append(tick() - start)
        }
        var detectionFrame = 0
        if setup.trigger == .fused {
            replay.mic.withUnsafeBufferPointer { samples in
                for i in stride(from: 0, to: samples.count, by: quantum) {
                    while detectionFrame < video.count && video[detectionFrame].time <= Double(i) / rate {
                        let (time, result) = video[detectionFrame]
                        detector.observe(result, at: time)
                        detectionFrame += 1
                    }
                    let start = tick()
                    let block = UnsafeBufferPointer(rebasing: samples[i..<min(i + quantum, samples.count)])
                    var reference: Float = 0
                    var slope: Float = monitorPCM || recordedSlope ? 0 : .infinity
                    if rejectBleed && setup.bleedRejection && !replay.speaker.isEmpty {
                        let k = i - Int(setup.bleedDelay * rate)
                        let lower = max(0, k - Int(rate * 0.004))
                        let upper = min(replay.speaker.count, k + Int(rate * 0.004))
                        if lower < upper {
                            for j in lower..<upper {
                                reference = max(reference, abs(replay.speaker[j]) * setup.bleedGain)
                                if recordedSlope && setup.bleedGain > 0 {
                                    slope = max(slope, replay.slopes[j] * setup.bleedGain)
                                } else if monitorPCM {
                                    let last = j > 0 ? replay.speaker[j - 1] : 0
                                    slope = max(slope, abs(replay.speaker[j] - last) * setup.bleedGain)
                                }
                            }
                        }
                    }
                    if let event = detector.process(
                        block, time: Double(i) / rate, rate: rate, reference: reference, slopeReference: slope)
                    {
                        onsets.append(event)
                    }
                    trial.audioCosts.append(tick() - start)
                }
            }
        }
        func advance(until deadline: Double) {
            while frameIndex < video.count && video[frameIndex].time <= deadline {
                let (available, result) = video[frameIndex]
                focus = result.scene
                for (index, velocity) in result.strikes
                where setup.trigger == .camera || setup.zones[index].cameraOnly {
                    trial.hits.append(Hit(available, setup.zones[index].id, velocity))
                }
                frameIndex += 1
            }
        }
        trial.onsets = onsets.map(\.time)
        var previous = -Double.infinity
        for onset in onsets {
            advance(until: onset.time + setup.lookAhead)
            let choice = focus.atOnset(previous: previous, current: onset.time)
            previous = onset.time
            trial.proposals.append(choice)
            let routes = choice.zones
            let peak = cd_splitPeak(onset.peak, Int32(routes.count))
            for i in routes {
                let zone = setup.zones[i]
                let velocity = zone.calibration.velocity(peak)
                trial.hits.append(Hit(onset.time + setup.lookAhead, zone.id, max(1, velocity)))
            }
        }
        advance(until: .infinity)
        return trial
    }
}

/// Cut between *strike groups*. Assign extra predictions to exactly one side
/// too, before matching. Neither side gets a free ±35 ms boundary window.
public struct ChronologicalSplit {
    public enum Part: String, CaseIterable { case full, dev, validation }
    public let boundary: Double
    public init(reference: [Hit]) throws {
        let sorted = reference.map(\.time).sorted()
        guard sorted.count >= 2, sorted.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let target = 0.6 * Double(sorted.count)
        guard
            let i = (1..<sorted.count).filter({ sorted[$0 - 1] < sorted[$0] })
                .min(by: { abs(Double($0) - target) < abs(Double($1) - target) })
        else { throw CocoaError(.fileReadCorruptFile) }
        boundary = (sorted[i - 1] + sorted[i]) / 2
    }
    public func select(_ hits: [Hit], _ part: Part) -> [Hit] {
        switch part {
        case .full: return hits
        case .dev: return hits.filter { $0.time < boundary }
        case .validation: return hits.filter { $0.time >= boundary }
        }
    }
    public func score(_ part: Part, reference: [Hit], predicted: [Hit]) -> Score {
        Score(reference: select(reference, part), predicted: select(predicted, part))
    }
}

extension Score {
    public func chords(size: Int? = nil) -> (complete: Int, total: Int) {
        let groups = Dictionary(grouping: pairs, by: \.reference.time).values.filter {
            size == nil ? $0.count > 1 : $0.count == size
        }
        return (groups.filter { $0.allSatisfy { $0.reference.zone == $0.prediction?.zone } }.count, groups.count)
    }
}

extension Score {
    public struct ZoneCount {
        public var correct = 0
        public var total = 0
        public var recall: Double? { total == 0 ? nil : Double(correct) / Double(total) }
        public var ratio: String { "\(correct)/\(total)" }
    }
    public var perZone: [String: ZoneCount] {
        var counts: [String: ZoneCount] = [:]
        for (ref, pred) in pairs {
            counts[ref.zone, default: ZoneCount()].total += 1
            if pred?.zone == ref.zone { counts[ref.zone, default: ZoneCount()].correct += 1 }
        }
        return counts
    }
    public var macro: Double {
        let rates = perZone.values.compactMap(\.recall)
        return rates.reduce(0, +) / Double(max(1, rates.count))
    }
    public var minimum: Double { perZone.values.compactMap(\.recall).min() ?? 0 }
    public var completion: Double? {
        let n = chords()
        return n.total == 0 ? nil : Double(n.complete) / Double(n.total)
    }
    /// Every supported pad, even a one-shot crash, participates. A set
    /// without chords cannot certify polyphony on its own.
    public var gateFailures: [String] {
        var reasons = [String]()
        if zonedPrecision < 0.90 { reasons.append("zoned-precision") }
        if zonedRecall < 0.90 { reasons.append("zoned-recall") }
        if macro < 0.75 { reasons.append("macro") }
        if minimum < 0.4 { reasons.append("minimum") }
        if let completion, completion < 0.5 { reasons.append("chords") }
        if f1 < 0.9 { reasons.append("note-F1") }
        if zonedF1 < 0.75 { reasons.append("zoned-F1") }
        return reasons
    }
    public func detail(_ id: String) -> String { perZone[id]?.ratio ?? "0/0" }
}
