import DrumDSP
import XCTest
@testable import CouchDrumsCore

final class DampingTests: XCTestCase {
    func testLegacyDefaultAndPerSettingRoundTrip() throws {
        var kit = Setup.tablePair
        let id = kit.zones[0].id
        kit.sounds[0].channels[id] = Mix(.ride)
        let before = try kit.json()
        XCTAssertFalse(String(decoding: before, as: UTF8.self).contains("damping"))
        XCTAssertNil(try Setup.read(before).sound.mix(for: kit.zones[0]).damping)
        kit.sounds[0].channels[id]?.damping = 0.65
        let copy = try Setup.read(kit.json())
        XCTAssertEqual(copy, kit)
        XCTAssertEqual(copy.sound.mix(for: kit.zones[0]).damping, 0.65)
        XCTAssertNil(copy.sound.mix(for: kit.zones[1]).damping)
        XCTAssertNil(copy.sounds[1].mix(for: kit.zones[0]).damping)
        for invalid: Float in [-0.1, 1.01, .nan, .infinity] {
            kit.sounds[0].channels[id]?.damping = invalid
            XCTAssertThrowsError(try kit.validate())
        }
    }

    func testCustomSampleTailUsesOutputTimeAtDifferentPitchesAndRates() throws {
        for rate in [44100.0, 48000.0, 96000.0] {
            for pitch: Float in [-12, 0, 12] {
                let original = try custom(rate: rate, tuning: pitch, damping: 0, quantum: 64)
                let held = Int(ceil(rate * 0.005))
                for damping: Float in [0.5, 1] {
                    let a = try custom(rate: rate, tuning: pitch, damping: damping, quantum: 64)
                    let b = try custom(rate: rate, tuning: pitch, damping: damping, quantum: 32)
                    XCTAssertEqual(a, b)
                    XCTAssertEqual(a.prefix(held), original.prefix(held))
                    XCTAssertGreaterThan(original[held], 0)
                    XCTAssertLessThan(a[held], original[held])
                    let decay = Int((rate * 0.06 / Double(damping * damping)).rounded())
                    let end = held + decay - 1
                    XCTAssertEqual(a[end] / original[end], 0.001, accuracy: 0.000001)
                    XCTAssertEqual(a.last, 0)
                    XCTAssertGreaterThan(original.last!, 0)
                }
            }
        }
    }

    private func custom(rate: Double, tuning: Float, damping: Float, quantum: Int) throws -> [Float] {
        let audio = cd_createEmpty()
        defer { cd_destroy(audio) }
        let samples = [Float](repeating: 0.25, count: 48000)
        let index = cd_import(audio, samples, Int32(samples.count), 44100)
        cd_prepare(audio, rate, rate)
        let route = CDRoute(zone: 0, sample: index, level: 1, pan: -1, tuning: tuning, soft: 0, hard: 1, curve: 1,
                            damping: damping)
        XCTAssertTrue(cd_play(audio, route, 127, 1))
        let count = Int(0.5 * rate)
        var left = [Float](repeating: 0, count: count), right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                for i in stride(from: 0, to: count, by: quantum) {
                    cd_output(audio, l.baseAddress! + i, r.baseAddress! + i, Int32(min(count-i, quantum)), 1 + Double(i)/rate)
                }
            }
        }
        XCTAssertTrue(right.allSatisfy { $0 == 0 })
        return left
    }

    func testChangingTheMixLeavesAnExistingVoiceAloneAndOnlyShortensTheNextHit() {
        func render(start: Float?, change: Float?) -> [Float] {
            let engine = DrumAudio()
            var setup = Setup.tablePair
            let id = setup.zones[0].id
            var mix = Mix(.crash1)
            mix.damping = start
            setup.sounds[0].channels[id] = mix
            XCTAssertTrue(engine.configure(setup))
            var result = [Float]()
            let samples = [Float](repeating: 0, count: 64)
            var left = samples, right = samples
            for frame in stride(from: 0, to: 16000, by: samples.count) {
                let time = 4 + Double(frame) / 48000
                if frame == 1024 {
                    setup.sounds[0].channels[id]?.damping = change
                    XCTAssertTrue(engine.configure(setup))
                }
                if frame == 0 || frame == 8192 { XCTAssertTrue(engine.play(0, velocity: 99, time: time)) }
                samples.withUnsafeBufferPointer {
                    engine.simulate($0, at: time, scene: nil, left: &left, right: &right)
                }
                result += left
            }
            for _ in 0..<2 { XCTAssertEqual(engine.poll()?.velocity, 99) }
            XCTAssertNil(engine.poll())
            return result
        }
        let natural = render(start: nil, change: nil)
        XCTAssertEqual(natural, render(start: 0, change: 0))
        let changed = render(start: nil, change: 1)
        XCTAssertEqual(changed.prefix(8192 + 240), natural.prefix(8192 + 240))
        XCTAssertNotEqual(changed.suffix(4096), natural.suffix(4096))
        let damped = render(start: 1, change: 1)
        XCTAssertTrue(damped[5100..<8192].allSatisfy { $0 == 0 })
        XCTAssertEqual(damped.prefix(8192), render(start: 1, change: nil).prefix(8192))
    }

    func testLoopReplaysTheRecordedEnvelopeAtTheDownbeat() {
        let dsp = cd_createEmpty()
        defer { cd_destroy(dsp) }
        let samples = [Float](repeating: 0.25, count: 12000)
        let slot = cd_import(dsp, samples, Int32(samples.count), 48000)
        cd_prepare(dsp, 48000, 48000)
        let pad = CDRoute(zone: 0, sample: slot, level: 1, pan: -1, tuning: 0,
                          soft: 0, hard: 1, curve: 1, damping: 1)
        XCTAssertTrue(cd_armLoop(dsp, 240))
        XCTAssertTrue(cd_play(dsp, pad, 127, 1))
        var left = [Float](repeating: 0, count: 64), right = left, result = [Float]()
        for frame in stride(from: 0, to: 54016, by: 64) {
            cd_output(dsp, &left, &right, 64, 1 + Double(frame) / 48000)
            result += left
        }
        XCTAssertGreaterThan(result[0], 0)
        XCTAssertEqual(result.prefix(6000), result[48000..<54000])
        XCTAssertEqual(result[53500], 0)
        XCTAssertEqual(cd_dropped(dsp), 0)
    }
}
