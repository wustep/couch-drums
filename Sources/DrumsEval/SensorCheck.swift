import AVFoundation
import CouchDrumsCore

/// Exercise production mDNS registration, browsing, acknowledgement, UDP
/// and the actual Mac output callback from two endpoints on the same host.
func sensorCheck() throws {
    let code = SensorLink.invitation()
    let engine = DrumAudio()
    var setup = Setup.couch
    for zone in setup.zones {
        var channel = Mix(zone.instrument)
        channel.level = 0.025
        setup.sounds[0].channels[zone.id] = channel
    }
    engine.configure(setup)
    try engine.start(input: false, quantum: 32)
    defer { engine.stop() }
    func now() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
    func wait(_ seconds: Double, until done: () -> Bool) throws {
        let end = now() + seconds
        while !done() {
            guard now() < end else { throw BenchError.invalid }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
        }
    }
    var paired = false
    var sent = [Double]()
    var received = [Double]()
    var scheduled = [Double]()
    var lastSequence: UInt64 = 0
    var wrong = false
    let host = SensorLink(
        trace: { print($0) }, status: { print("Host", $0) },
        receive: { packet in
            DispatchQueue.main.async {
                let t = now()
                if packet.sequence <= lastSequence
                    || !engine.playRemote(packet, setup: setup, time: t)
                {
                    wrong = true
                }
                lastSequence = packet.sequence
                received.append(t)
            }
        })
    let client = SensorLink(
        trace: { print($0) },
        status: { state in
            print("Client", state)
            DispatchQueue.main.async { paired = state == "Paired" }
        }, receive: { _ in })
    defer {
        host.stop()
        client.stop()
    }
    let start = now()
    host.host(code: code)
    client.connect(code: code)
    try wait(12) { paired }
    print("Bonjour paired in", String(format: "%.2f ms", (now() - start) * 1000))
    for i in 0..<32 {
        let index = i % setup.zones.count
        sent.append(now())
        client.transmit(zone: setup.zones[index], velocity: 40 + i)
        try wait(0.7) {
            guard let event = engine.poll() else { return false }
            if event.zone != index || event.velocity != 40 + i { wrong = true }
            scheduled.append(event.output)
            return true
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.018))
    }
    guard paired, !wrong, received.count == sent.count, scheduled.count == sent.count, engine.dropped == 0 else {
        throw BenchError.invalid
    }
    print("Authenticated UDP to Mac control queue", summarize(zip(received, sent).map(-)))
    print("Transmit to scheduled Mac output", summarize(zip(scheduled, sent).map(-)))
    print(
        engine.backend, engine.frames, "frames · matched", scheduled.count, "of", sent.count, "· drops",
        engine.dropped)
}
