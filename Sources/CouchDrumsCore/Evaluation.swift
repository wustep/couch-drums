import Dispatch
import Foundation

@inline(__always) private func tick() -> Double { Double(DispatchTime.now().uptimeNanoseconds) * 1e-9 }

public struct Score {
    public let expected, detected, matched, correctZone: Int
    public let errors: [Double]
    public let velocityMAE: Double
    public var precision: Double { Double(matched) / Double(max(1, detected)) }
    public var recall: Double { Double(matched) / Double(max(1, expected)) }
    public var f1: Double { 2 * Double(matched) / Double(max(1, expected + detected)) }
    public var accuracy: Double { Double(correctZone) / Double(max(1, matched)) }
    public var zonedF1: Double { 2 * Double(correctZone) / Double(max(1, expected + detected)) }
    public init(reference: [Hit], predicted: [Hit], tolerance: Double = 0.035) {
        expected = reference.count
        detected = predicted.count
        // Greedy nearest-time assignment without replacement. Simultaneous
        // ties prefer matching the right member of a chord.
        let refs = reference.sorted { ($0.time, $0.zone) < ($1.time, $1.zone) }
        let events = predicted.sorted { ($0.time, $0.zone) < ($1.time, $1.zone) }
        var used = Set<Int>()
        var offsets = [Double]()
        var velocities = [Double]()
        var zones = 0
        for event in events {
            let candidates = refs.indices.filter {
                !used.contains($0) && abs(refs[$0].time - event.time) <= tolerance
            }
            guard
                let j = candidates.min(by: { a, b in
                    let da = abs(refs[a].time - event.time)
                    let db = abs(refs[b].time - event.time)
                    return da == db ? (refs[a].zone == event.zone && refs[b].zone != event.zone) : da < db
                })
            else { continue }
            used.insert(j)
            offsets.append(event.time - refs[j].time)
            if event.zone == refs[j].zone { zones += 1 }
            velocities.append(abs(Double(event.velocity) - Double(refs[j].velocity)))
        }
        matched = offsets.count
        correctZone = zones
        errors = offsets
        velocityMAE = velocities.reduce(0, +) / Double(max(1, velocities.count))
    }
}

public struct Trial {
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
        var detector = OnsetDetector(threshold: setup.threshold)
        let motion = MotionTracker(setup)
        motion.predict = predict
        let pose = PoseTracker()
        var trial = Trial()
        var focus = [Int]()
        var frameIndex = 0
        var hints: [Point] = []
        var onsets: [(time: Double, peak: Float)] = []
        let quantum = max(1, min(self.quantum, 64))
        if setup.trigger == .fused {
            replay.mic.withUnsafeBufferPointer { samples in
                for i in stride(from: 0, to: samples.count, by: quantum) {
                    let start = tick()
                    let block = UnsafeBufferPointer(rebasing: samples[i..<min(i + quantum, samples.count)])
                    var reference: Float = 0
                    if rejectBleed && !replay.speaker.isEmpty {
                        let k = i - Int(setup.bleedDelay * rate)
                        let lower = max(0, k - Int(rate * 0.004))
                        let upper = min(replay.speaker.count, k + Int(rate * 0.004))
                        if lower < upper {
                            for j in lower..<upper {
                                reference = max(reference, abs(replay.speaker[j]) * setup.bleedGain)
                            }
                        }
                    }
                    if let event = detector.process(
                        block, time: Double(i) / rate, rate: rate, reference: reference)
                    {
                        onsets.append(event)
                    }
                    trial.audioCosts.append(tick() - start)
                }
            }
        }
        func advance(until deadline: Double) throws {
            while frameIndex < replay.session.frameTimes.count {
                let captured = replay.session.frameTimes[frameIndex]
                let arrival = useArrivalTimes ? replay.session.frameArrivals?[frameIndex] : nil
                let available = arrival ?? (captured + delay)
                guard available <= deadline else { break }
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
                focus = result.focus
                for (index, velocity) in result.strikes
                where setup.trigger == .camera || setup.zones[index].cameraOnly {
                    trial.hits.append(Hit(available, setup.zones[index].id, velocity))
                }
                trial.videoCosts.append(tick() - start)
                frameIndex += 1
            }
        }
        for onset in onsets {
            try advance(until: onset.time + setup.lookAhead)
            for i in focus {
                let zone = setup.zones[i]
                let velocity = zone.calibration.velocity(onset.peak)
                if velocity > 0 { trial.hits.append(Hit(onset.time + setup.lookAhead, zone.id, velocity)) }
            }
        }
        try advance(until: .infinity)
        return trial
    }
}
