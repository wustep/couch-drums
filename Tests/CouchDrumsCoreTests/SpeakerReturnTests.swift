import DrumDSP
import XCTest
@testable import CouchDrumsCore

/// A generated room between the app's speaker and its mic. No device is opened.
private struct Room {
    let taps: [(delay: Int, gain: Float)]
    var loudness: Float = 0.001
    /// Seconds between knocks on the table, and how loud they are.
    var knocks: (every: Double, peak: Float)?
    private var ring: Float = 0, clock = 0
    private var past = [Float](repeating: 0, count: 1 << 15)
    private var now = 0, low: Float = 0, seed: UInt32

    init(delay: Double, gain: Float, seed: UInt32) {
        self.seed = seed
        let first = Int(delay * 48000)
        var taps: [(Int, Float)] = [(first, 1), (first + 101, 0.5), (first + 226, -0.35), (first + 446, 0.25)]
        for i in 0..<160 {
            let at = Double(i) * 0.0013 + 0.012
            taps.append((first + Int(at * 48000), (i * 7 % 3 == 0 ? -1 : 1) * 0.09 * Float(exp(-at / 0.05))))
        }
        self.taps = taps.map { ($0.0, $0.1 * gain) }
    }
    mutating func noise() -> Float {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return (Float(seed) / Float(UInt32.max) * 2 - 1) * loudness
    }
    mutating func hear(_ out: [Float]) -> [Float] {
        out.map { x in
            low += 0.024 * (x - low)  // a small speaker has little below 180 Hz
            past[now] = x - low
            var sum = noise()
            if let knocks {
                if clock % Int(knocks.every * 48000) == 0 { ring = knocks.peak }
                sum += ring * (sin(Float(clock % 48000) * 0.055) + noise() / loudness * 0.4)
                ring *= 0.9985
                clock += 1
            }
            for tap in taps { sum += past[(now - tap.delay) & (past.count - 1)] * tap.gain }
            now = (now + 1) & (past.count - 1)
            return sum
        }
    }
}

final class SpeakerReturnTests: XCTestCase {
    /// The setup check, as the app runs it.
    private func listen(_ kit: OpaquePointer, _ run: (Double) -> Void) -> ClickReturn {
        var check = ClickReturn(inputRate: 48000, outputRate: 48000)
        var samples = [Float](repeating: 0, count: 24576), offset = 0.0, last = [Float]()
        while !check.finished {
            cd_probe(kit, false)
            var count = 0
            for _ in 0..<40 where count == 0 {
                run(0.02)
                count = Int(cd_probeInput(kit, &samples, Int32(samples.count), &offset))
            }
            guard count > 0 else { XCTFail("No samples after the click"); break }
            let heard = Array(samples.prefix(count))
            XCTAssertNotEqual(heard, last, "The same click was counted twice")
            last = heard
            check.add(heard, offset: offset)
        }
        return check
    }
    /// With a pad in focus, as in the app, the mic can answer a sound with a drum.
    private func checkWithPad(_ room: Room, listening: Bool) -> (check: ClickReturn, notes: Int) {
        let kit = cd_create()
        defer { cd_destroy(kit) }
        cd_settings(kit, 0.018, 0.004, 0.18, 0, listening)
        let snare = Int32(Instrument.snare.index)
        let route = CDRoute(zone: 0, sample: snare, level: 0.85, pan: 0, tuning: 0, soft: 0.001, hard: 0.1, curve: 0.5, damping: 0)
        var none = route
        none.zone = -1
        XCTAssertTrue(cd_focus(kit, route, none))
        var room = room, clock = 1.0, mic = [Float](repeating: 0, count: 64), notes = 0
        let heard = listen(kit) { seconds in
            for _ in 0..<Int(seconds * 750) {
                var left = mic, right = mic
                cd_input(kit, &mic, 64, clock)
                cd_output(kit, &left, &right, 64, clock)
                mic = room.hear(zip(left, right).map { ($0 + $1) / 2 })
                clock += 64.0 / 48000
                var event = CDEvent()
                while cd_poll(kit, &event) { if event.mic { notes += 1 } }
            }
        }
        return (heard, notes)
    }

    /// Taps between clicks would play drums over the next one. The check turns the trigger off.
    func testTapsDoNotPlayDrumsDuringTheCheck() throws {
        for gain in [Float(0.1), 0.3, 0.8] {
            var room = Room(delay: 0.047, gain: gain, seed: 3)
            room.knocks = (0.23, 0.3)
            let quiet = checkWithPad(room, listening: false)
            XCTAssertEqual(quiet.notes, 0)
            XCTAssertEqual(quiet.check.clicks, 3)
            XCTAssertEqual(try XCTUnwrap(quiet.check.result).delay, 0.047 + 64.0 / 48000, accuracy: 0.001)
            let playing = checkWithPad(room, listening: true)
            XCTAssertGreaterThan(playing.notes, 0)
            XCTAssertGreaterThan(playing.check.clicks, 3)
        }
    }

    private func check(_ room: Room) -> ClickReturn {
        let kit = cd_create()
        defer { cd_destroy(kit) }
        cd_settings(kit, 0.018, 0.004, 0.18, 0, true)
        var room = room, clock = 1.0, mic = [Float](repeating: 0, count: 64)
        func run(_ seconds: Double) {
            for _ in 0..<Int(seconds * 750) {
                var left = mic, right = mic
                cd_input(kit, &mic, 64, clock)
                cd_output(kit, &left, &right, 64, clock)
                mic = room.hear(zip(left, right).map { ($0 + $1) / 2 })
                clock += 64.0 / 48000
            }
        }
        run(0.3)
        return listen(kit, run)
    }

    func testFindsTheSpeakerWithThreeClicks() throws {
        for delay in [0.004, 0.012, 0.047, 0.12, 0.19] {
            for gain in [Float(0.05), 0.2, 0.8] {
                let check = check(Room(delay: delay, gain: gain, seed: 5))
                let heard = try XCTUnwrap(check.result)
                XCTAssertEqual(check.clicks, 3)
                // The generated mic hears each block one block later.
                XCTAssertEqual(heard.delay, delay + 64.0 / 48000, accuracy: 0.001)
                XCTAssertEqual(heard.gain, gain, accuracy: gain * 0.35)
            }
        }
    }

    /// Headphones. The old check took any sound above 0.001 for the click.
    func testRoomNoiseIsNotAClick() {
        for loudness in [Float(0.0005), 0.003, 0.03, 0.2] {
            for knocks in [nil, (every: 0.13, peak: Float(0.3)), (every: 0.31, peak: Float(0.05))] {
                var room = Room(delay: 0.012, gain: 0, seed: 9)
                room.loudness = loudness
                room.knocks = knocks
                let check = check(room)
                XCTAssertNil(check.result)
                XCTAssertEqual(check.clicks, ClickReturn.limit)
            }
        }
    }

    func testKnocksDoNotMoveTheDelay() throws {
        for every in [0.13, 0.21, 0.37] {
            var room = Room(delay: 0.047, gain: 0.3, seed: 3)
            room.knocks = (every, 0.4)
            XCTAssertEqual(try XCTUnwrap(check(room).result).delay, 0.047 + 64.0 / 48000, accuracy: 0.001)
        }
    }

    func testMicAndSpeakerMayRunAtDifferentRates() throws {
        for (input, output) in [(44100.0, 48000.0), (48000.0, 44100.0), (16000.0, 48000.0)] {
            var check = ClickReturn(inputRate: input, outputRate: output)
            for n in 0..<3 {
                let offset = -0.0005 * Double(n)
                check.add((0..<Int(0.226 * input)).map { i in
                    let k = (Double(i) / input + offset - 0.03) * output
                    return k < 0 || k >= 480 ? 0.0002 * Float(i % 7 - 3) : Float(0.06 * sin(k * (0.21 + 0.0009 * k)) * exp(-k * 0.008))
                }, offset: offset)
            }
            XCTAssertEqual(try XCTUnwrap(check.result).delay, 0.03, accuracy: 0.0005)
        }
    }

    /// Notes the mic adds on its own after the app plays each sound.
    private func falseNotes(gain: Float, delay: Double, threshold: Float, checked: Bool) -> (notes: Int, extra: Int, echo: Float) {
        let kit = cd_create()
        defer { cd_destroy(kit) }
        var room = Room(delay: delay, gain: gain, seed: 71)
        var clock = 1.0, mic = [Float](repeating: 0, count: 64)
        var extra = 0
        func run(_ seconds: Double) {
            for _ in 0..<Int(seconds * 750) {
                var left = mic, right = mic
                cd_input(kit, &mic, 64, clock)
                cd_output(kit, &left, &right, 64, clock)
                mic = room.hear(zip(left, right).map { ($0 + $1) / 2 })
                clock += 64.0 / 48000
                var event = CDEvent()
                while cd_poll(kit, &event) { if event.mic { extra += 1 } }
            }
        }
        let setup = Setup.desk
        var bleed = setup.bleedGain, back = delay
        cd_settings(kit, threshold, back, bleed, 0, true)
        run(0.3)
        var echo: Float = 0
        if checked, let heard = listen(kit, run).result {
            (back, echo) = heard
            bleed = min(2, max(0.02, echo * 1.55))
            cd_settings(kit, threshold, back, bleed, 0, true)
        }
        let silent = CDRoute(zone: 0, sample: 0, level: 0, pan: 0, tuning: 0, soft: 0.0001, hard: 0.5, curve: 0.5, damping: 0)
        var none = silent
        none.zone = -1
        cd_focus(kit, silent, none)
        run(0.2)
        extra = 0
        var notes = 0
        for sample in 0..<(Kit.allCases.count * Instrument.allCases.count) {
            for velocity in [50, 90, 127] {
                let route = CDRoute(zone: 1, sample: Int32(sample), level: 0.85, pan: 0, tuning: 0,
                                    soft: 0.001, hard: 0.5, curve: 0.5, damping: 0)
                XCTAssertTrue(cd_play(kit, route, Int32(velocity), clock))
                notes += 1
                run(0.9)
            }
        }
        return (notes, extra, echo)
    }

    /// Hear softer taps halves the threshold after the speaker was checked.
    func testACheckedSpeakerAddsNoNotesAtEitherSensitivity() {
        for delay in [0.012, 0.047] {
            for gain in [Float(0.05), 0.2, 0.8] {
                for threshold in [Float(0.018), 0.009] {
                    XCTAssertEqual(falseNotes(gain: gain, delay: delay, threshold: threshold, checked: true).extra, 0)
                }
            }
        }
    }

    /// Why the setup card asks for the check instead of trusting the default.
    func testSkippingTheCheckLetsALoudSpeakerRepeatNotes() {
        let skipped = falseNotes(gain: 0.4, delay: 0.012, threshold: 0.018, checked: false)
        XCTAssertGreaterThan(skipped.extra, skipped.notes / 2)
    }

    /// COUCH_SPEAKER_SWEEP=1 prints every condition in eval/opus8/speaker.csv.
    func testSweep() throws {
        guard ProcessInfo.processInfo.environment["COUCH_SPEAKER_SWEEP"] != nil else { throw XCTSkip("Study only") }
        print("SWEEP delay_ms,room_gain,measured_gain,checked,notes,extra,softer_extra")
        for delay in [0.012, 0.047] {
            for gain in [Float(0.02), 0.05, 0.1, 0.2, 0.4, 0.8] {
                for checked in [true, false] {
                    let a = falseNotes(gain: gain, delay: delay, threshold: 0.018, checked: checked)
                    let b = falseNotes(gain: gain, delay: delay, threshold: 0.009, checked: checked)
                    print("SWEEP \(Int(delay * 1000)),\(gain),\(String(format: "%.3f", a.echo)),\(checked),\(a.notes),\(a.extra),\(b.extra)")
                }
            }
        }
    }
}
