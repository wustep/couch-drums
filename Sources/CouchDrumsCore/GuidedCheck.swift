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

    private static func record(at url: URL, setup: Setup, exercise: SessionRecorder.Exercise,
                               quantum: Int, skipping: Set<Int>) throws -> [Hit] {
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
        let tail = recorder.pattern.restStart == nil ? 0.0 : 0.02
        let blocks = Int(ceil((recorder.pattern.duration + tail) * rate / Double(quantum)))
        var samples = [Float](repeating: 0, count: blocks * quantum)
        for (i, cue) in recorder.pattern.prompts.enumerated() where !skipping.contains(i) {
            let time = cue.time + Double(i % 5 - 2) * 0.017
            let peak = 0.18 + Float(i % 4) * 0.05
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
            for i in stride(from: 0, to: pcm.count, by: quantum) {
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
                    recorder.append(event, zone: setup.zones[event.zone].id)
                }
                audio.drain { recorder.append(time: $0, pcm: $1, reference: $2, slope: $3) }
            }
        }
        audio.record(false)
        guard audio.dropped == 0 else { throw CocoaError(.fileWriteUnknown) }
        let drained = recorder.capturedPairEnd(inputFrames: quantum) && audio.recordingRoutesDrained
        _ = try recorder.finish(routesDrained: drained)
        return taps
    }
}
