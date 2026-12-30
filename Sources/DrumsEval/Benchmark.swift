import AVFoundation
import CouchDrumsCore
import Foundation

func summarize(_ values: [Double]) -> String {
    guard !values.isEmpty else { return "unavailable" }
    let ordered = values.sorted()
    func percentile(_ p: Double) -> Double { ordered[Int((Double(ordered.count - 1) * p).rounded())] }
    return String(
        format: "median %.6f ms  p95 %.6f ms  n=%d", percentile(0.5) * 1000, percentile(0.95) * 1000,
        ordered.count)
}

func hardwareBenchmark() throws {
    let status = AVCaptureDevice.authorizationStatus(for: .audio)
    if status == .notDetermined {
        let done = DispatchSemaphore(value: 0)
        AVCaptureDevice.requestAccess(for: .audio) { _ in done.signal() }
        guard done.wait(timeout: .now() + 30) == .success else { throw AudioFailure.permission }
    }
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw AudioFailure.permission }
    var setup = Setup.desk
    setup.threshold = 0.002
    setup.zones[0].calibration.soft = 0.001
    setup.zones[0].calibration.hard = 0.025
    setup.sounds[0].channels["hiHat"] = Mix(.snare)
    setup.sounds[0].channels["hiHat"]?.level = 0.18
    // With all unprompted events disabled, only an actual mic transient
    // in a probe window can produce a response. No recorded audio is saved.
    setup.trigger = .camera
    let engine = DrumAudio()
    engine.configure(setup)
    let requested = UInt32(CommandLine.arguments.dropFirst(2).first ?? "32") ?? 32
    let check = try RouteCheck(aggregate: args.contains("--aggregate"))
    defer { check.finish() }
    try engine.start(input: true, quantum: requested, inputUID: check.uid, outputUID: check.uid)
    defer { engine.stop() }
    Thread.sleep(forTimeInterval: 0.4)
    check.inspect(engine)
    print(engine.backend, "requested", requested, "HAL input/output", engine.deviceQuanta)
    print("Input \(engine.rate) Hz, output \(engine.outputRate) Hz, render quantum \(engine.frames) frames")
    var echoes: [(delay: Double, gain: Float)] = []
    var responses: [Played] = []
    var probeDelays: [Double] = []
    let route = engine.hardwareLatency
    if let route {
        for (name, end) in [("Input", route.input), ("Output", route.output)] {
            print(
                name, "device", end.device, "+ stream", end.stream, "+ safety", end.safety,
                "frames at", end.rate, "Hz",
                String(format: "(%.3f ms hardware, %.3f ms safety)", end.hardware * 1000, end.margin * 1000))
        }
        print(
            String(
                format: "Both directions · hardware %.3f ms · safety %.3f ms · combined %.3f ms",
                route.hardware * 1000, route.safety * 1000, (route.hardware + route.safety) * 1000))
    } else {
        print("HAL route properties unavailable. No round-trip estimate.")
    }
    for _ in 0..<5 {
        engine.probe()
        Thread.sleep(forTimeInterval: 0.36)
        if let probe = engine.echo { echoes.append(probe) }
    }
    print("Measured speaker → mic acoustic return peak (separate)", summarize(echoes.map(\.delay)))
    guard echoes.count >= 3, let calibration = ProbeCalibration(returns: echoes) else {
        throw BenchError.noSignal
    }
    setup.threshold = calibration.threshold
    engine.configure(setup)
    print("Calibrated mic threshold", setup.threshold)
    for _ in 0..<12 {
        engine.probe(trigger: true)
        Thread.sleep(forTimeInterval: 0.35)
        while let event = engine.poll() {
            if event.mic && event.latency >= 0 && event.latency < 0.2 {
                responses.append(event)
                probeDelays.append(event.input - engine.probeTime)
            }
        }
    }
    guard !responses.isEmpty else { throw BenchError.noSignal }
    print("Probe output → detected mic threshold", summarize(probeDelays))
    let near = probeDelays.filter(calibration.matches).count
    print("Thresholds within 10 ms of acoustic peak", near, "of", probeDelays.count)
    if near < responses.count {
        print("Possible room-noise triggers. Scheduling statistics include every response.")
    }
    let latencies = responses.map(\.latency)
    print(
        "DSP scheduling · mic onset timestamp → first sample output buffer", summarize(latencies), "drops",
        engine.dropped)
    print("  input timestamp → detector enqueue", summarize(responses.map { $0.accepted - $0.input }))
    print("  enqueue → voice scheduling", summarize(responses.map { $0.scheduled - $0.accepted }))
    print("  scheduling → output timestamp", summarize(responses.map { $0.output - $0.scheduled }))
    print("  input block timestamp → output timestamp", summarize(responses.map { $0.output - $0.inputBlock }))
    print(
        "  threshold offsets in input frames",
        responses.map { Int((($0.input - $0.inputBlock) * engine.rate).rounded()) })
    if let route {
        print(
            "Estimated total IO round trip · DSP + device + stream",
            summarize(latencies.map { route.estimatedRoundTrip(scheduling: $0) }))
        print(
            "HAL safety margins are reflected in callback timestamps. Do not add them or the acoustic peak again."
        )
    }
    guard near == 12 && responses.count == 12 else { throw BenchError.unverified }
}
enum BenchError: String, Error, LocalizedError {
    case unverified =
        "Incomplete or off-time click responses. Check the room and volume before using these numbers."
    case noSignal = "No probe returned. Use speakers and an audible level in a quiet room."
    case invalid = "Invalid or missing input. Run couch-drums-eval help for usage."
    var errorDescription: String? { rawValue }
}
