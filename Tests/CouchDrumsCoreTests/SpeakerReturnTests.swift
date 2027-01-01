import DrumDSP
import XCTest
@testable import CouchDrumsCore

/// A generated room between the app's speaker and its mic. No device is opened.
private struct Room {
    let taps: [(delay: Int, gain: Float)]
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
        return (Float(seed) / Float(UInt32.max) * 2 - 1) * 0.001
    }
    mutating func hear(_ out: [Float]) -> [Float] {
        out.map { x in
            low += 0.024 * (x - low)  // a small speaker has little below 180 Hz
            past[now] = x - low
            var sum = noise()
            for tap in taps { sum += past[(now - tap.delay) & (past.count - 1)] * tap.gain }
            now = (now + 1) & (past.count - 1)
            return sum
        }
    }
}

final class SpeakerReturnTests: XCTestCase {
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
        cd_probe(kit, false)
        run(0.5)
        let echo = cd_echoGain(kit)
        if checked {
            back = cd_echo(kit)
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
