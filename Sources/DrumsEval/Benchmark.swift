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
    try engine.start(input: true, quantum: requested)
    defer { engine.stop() }
    Thread.sleep(forTimeInterval: 0.4)
    print(engine.backend, "requested", requested, "HAL input/output", engine.deviceQuanta)
    print("Input \(engine.rate) Hz, output \(engine.outputRate) Hz, render quantum \(engine.frames) frames")
    var echoes: [Double] = []
    var latencies: [Double] = []
    for _ in 0..<5 {
        engine.probe()
        Thread.sleep(forTimeInterval: 0.36)
        if let probe = engine.echo { echoes.append(probe.delay) }
    }
    print("Output timestamp → acoustic return peak", summarize(echoes))
    guard !echoes.isEmpty else { throw BenchError.noSignal }
    for _ in 0..<12 {
        engine.probe(trigger: true)
        Thread.sleep(forTimeInterval: 0.35)
        while let event = engine.poll() {
            if event.mic && event.latency >= 0 && event.latency < 0.2 { latencies.append(event.latency) }
        }
    }
    print("Mic onset → first sample output timestamp", summarize(latencies), "drops", engine.dropped)
    if latencies.isEmpty { throw BenchError.noSignal }
}
enum BenchError: String, Error, LocalizedError {
    case noSignal = "No probe returned. Use speakers and an audible level in a quiet room."
    case invalid = "Invalid or missing input. Run couch-drums-eval help for usage."
    var errorDescription: String? { rawValue }
}
