import Foundation

extension Synthetic {
    /// Exercise both recorder inputs, the DSP rings, live route mapping and
    /// auto-labeller without opening a camera or writing to the user's library.
    /// Ground truth is used only to synthesize light and sound.
    @discardableResult
    public static func recordGuided(at url: URL, skipping: Set<Int> = []) throws -> [Hit] {
        try record(at: url, setup: .desk, exercise: .guided(tempo: nil), quantum: 32, skipping: skipping)
    }

    public static func recordPair(at url: URL, quantum: Int, skipping: Set<Int> = []) throws -> [Hit] {
        let setup = Setup.tablePair
        let pair = SessionRecorder.Exercise.pair(first: setup.zones[1].id, second: setup.zones[0].id)
        guard quantum == 32 || quantum == 64 else { throw AudioFailure.unavailable }
        return try record(at: url, setup: setup, exercise: pair, quantum: quantum, skipping: skipping)
    }

    /// Six guide taps per pad and both fast phrases. `retry` leaves out one tap
    /// of the first phrase, so it has to be played again.
    public static func recordPhrases(at url: URL, quantum: Int, retry: Bool = false) throws -> [Hit] {
        let setup = Setup.tablePair
        let pads = [setup.zones[1].id, setup.zones[0].id]
        guard quantum == 32 || quantum == 64, let check = FastCheck(pads[0], pads[1]) else {
            throw AudioFailure.unavailable
        }
        let orders = (retry ? [Array(check.phrases[0].order.dropLast())] : []) + check.phrases.map(\.order)
        return try record(at: url, setup: setup, exercise: .phrases(first: pads[0], second: pads[1]),
                          quantum: quantum, skipping: [], phrases: orders.map { $0.map { pads[$0] } })
    }

    private static func record(at url: URL, setup: Setup, exercise: SessionRecorder.Exercise,
                               quantum: Int, skipping: Set<Int>, phrases: [[String]] = []) throws -> [Hit] {
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw CocoaError(.fileWriteFileExists)
        }
        let start = 100.0
        let rate = 48_000.0
        let delay = 0.012
        let recorder = try SessionRecorder(at: url, setup: setup, rate: rate, start: start,
                                           quantum: quantum, exercise: exercise)
        let audio = DrumAudio()
        audio.configure(setup)
        audio.record(true)
        let tracker = MotionTracker(setup)
        var taps = [Hit]()
        var check = recorder.phrasePads.flatMap { FastCheck($0[0], $0[1]) }
        let tail = recorder.pattern.restStart == nil ? 0.0 : 0.02
        let blocks = Int(ceil((recorder.pattern.duration + tail) * rate / Double(quantum)))
        var samples = [Float](repeating: 0, count: blocks * quantum)
        var cues = recorder.pattern.prompts.enumerated().filter { !skipping.contains($0.offset) }.map {
            (time: $0.element.time + Double($0.offset % 5 - 2) * 0.017, zone: $0.element.zone, index: $0.offset)
        }
        var next = (recorder.pattern.freePlayStart ?? 0) + 0.5
        for phrase in phrases {
            for zone in phrase {
                cues.append((next, zone, cues.count))
                next += 0.125
            }
            next += 1.1
        }
        for cue in cues {
            let time = cue.time
            let peak = 0.18 + Float(cue.index % 4) * 0.05
            taps.append(Hit(time, cue.zone, Calibration().velocity(peak)))
            let onset = Int((time * rate).rounded())
            for j in 0..<480 {
                samples[onset + j] = peak * exp(-Float(j) / 85) * cos(Float(j) * 0.22)
            }
        }
        func image(at time: Double) -> GrayFrame {
            let w = 160
            let h = 90
            var pixels = [UInt8](repeating: 35, count: w * h)
            if let tap = taps.first(where: { abs($0.time - time) < 0.09 }),
                let center = setup.zones.first(where: { $0.id == tap.zone })?.center
            {
                let x = Int(center.x * Double(w))
                let y = Int((center.y - 2 * abs(time - tap.time)) * Double(h))
                for r in (y - 7)...y {
                    for c in (x - 4)...(x + 4) { pixels[r * w + c] = 218 }
                }
            }
            return GrayFrame(width: w, height: h, pixels: pixels, time: start + time)
        }
        var frame = 0
        var left = [Float](repeating: 0, count: quantum)
        var right = left
        try samples.withUnsafeBufferPointer { pcm in
            for i in stride(from: 0, to: pcm.count, by: quantum) where check?.finished != true {
                let t = Double(i) / rate
                var scene: Focus?
                let capture = Double(frame) / 60
                if capture + delay <= t {
                    let input = image(at: capture)
                    scene = tracker.process(input, lag: delay).scene
                    try recorder.append(input, arrival: input.time + delay)
                    frame += 1
                }
                let block = UnsafeBufferPointer(rebasing: pcm[i..<i + quantum])
                audio.simulate(block, at: start + t, scene: scene, left: &left, right: &right)
                while let event = audio.poll() {
                    let zone = setup.zones[event.zone].id
                    recorder.append(event, zone: zone)
                    if let free = recorder.pattern.freePlayStart, event.mic, event.input >= start + free {
                        check?.observe(zone, at: event.input)
                    }
                }
                check?.advance(to: start + t)
                audio.drain { recorder.append(time: $0, pcm: $1, reference: $2, slope: $3) }
            }
        }
        audio.record(false)
        guard audio.dropped == 0 else { throw CocoaError(.fileWriteUnknown) }
        let drained = recorder.capturedPairEnd(inputFrames: quantum) && audio.recordingRoutesDrained
        _ = try recorder.finish(routesDrained: drained, fast: check)
        return taps
    }
}
