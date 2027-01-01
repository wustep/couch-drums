import DrumDSP
import XCTest

@testable import CouchDrumsCore

final class FeltKitTests: XCTestCase {
    // A mono 48 kHz, 16-bit PCM WAV containing [0.5, -0.25, 0.125, 0].
    private let wav = Data([
        82, 73, 70, 70, 44, 0, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32,
        16, 0, 0, 0, 1, 0, 1, 0, 128, 187, 0, 0, 0, 119, 1, 0, 2, 0, 16, 0,
        100, 97, 116, 97, 8, 0, 0, 0, 0, 64, 0, 224, 0, 16, 0, 0,
    ])

    func testTemplatesIncludeSelectableFeltWithoutChangingDefault() throws {
        for var setup in [Setup.couch, .starter, .desk] {
            XCTAssertEqual(setup.sound.kit, .metal)
            let sounds = setup.sounds
            setup.selectOrAddKit(.felt)
            XCTAssertEqual(setup.sounds, sounds)
            XCTAssertEqual(setup.sound.kit, .felt)
            XCTAssertEqual(setup.sound.name, "Felt")
            XCTAssertEqual(try Setup.read(setup.json()), setup)
        }
    }

    func testLegacySettingsRemainIntactAndAddFeltOnlyOnceOnRequest() throws {
        var legacy = Setup.desk
        legacy.sounds = [Kit.metal, .acoustic, .electronic].map(SoundSetting.init)
        legacy.activeSound = 2
        legacy.sounds[2].name = "My own kit"
        var mix = Mix(.crash2)
        mix.pan = -0.6
        mix.tuning = 3.5
        mix.sample = "custom"
        legacy.samples["custom"] = wav
        legacy.sounds[2].channels["snare"] = mix

        var restored = try Setup.read(legacy.json())
        XCTAssertEqual(restored, legacy)
        restored.selectOrAddKit(.felt)
        XCTAssertEqual(restored.activeSound, legacy.sounds.count)
        XCTAssertEqual(restored.sound.kit, .felt)
        XCTAssertTrue(restored.sound.channels.isEmpty)
        XCTAssertEqual(restored.sounds.dropLast(), legacy.sounds[...])
        XCTAssertEqual(restored.samples, legacy.samples)
        restored.sounds[restored.activeSound].name = "Muted"
        let edited = restored
        restored.selectOrAddKit(.electronic)
        XCTAssertEqual(restored.sound, legacy.sound)
        restored.selectOrAddKit(.felt)
        XCTAssertEqual(restored, edited)
    }

    func testImportsFollowAllBuiltInSlotsAndSurvivePrepare() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        var positive: [Float] = [0.5, 0, 0]
        var negative: [Float] = [-0.25, 0, 0]
        let first = cd_import(dsp, &positive, 3, 48000)
        let second = cd_import(dsp, &negative, 3, 48000)
        guard first >= 36 else { return XCTFail("Import returned slot \(first) inside the built-in banks") }
        XCTAssertEqual(first, Int32(Kit.allCases.count * Instrument.allCases.count))
        XCTAssertEqual(second, first + 1)

        func render(_ sample: Int32) -> [Float] {
            cd_prepare(dsp, 48000, 48000)
            let route = CDRoute(zone: 0, sample: sample, level: 1, pan: -1, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
            XCTAssertTrue(cd_play(dsp, route, 127, 1))
            var left = [Float](repeating: 0, count: 128)
            var right = left
            cd_output(dsp, &left, &right, 128, 1)
            return left
        }
        XCTAssertEqual(Array(render(first).prefix(3)), positive)
        var attacks = Set<[Float]>()
        for sample in 0..<first {
            let attack = render(sample)
            XCTAssertTrue(attack.contains { abs($0) > 0.001 }, "Silent slot \(sample)")
            XCTAssertTrue(attacks.insert(attack).inserted, "Duplicate attack in slot \(sample)")
        }
        XCTAssertEqual(Array(render(second).prefix(3)), negative)
        XCTAssertEqual(Array(render(first).prefix(3)), positive)
    }

    func testReorderedSettingsRouteToTheirBanksAndImportsOverrideOnlyTheirPad() throws {
        var setup = Setup.couch
        setup.trigger = .camera
        setup.sounds.reverse()
        setup.samples["custom"] = wav
        let audio = DrumAudio()
        try audio.load(setup)
        let reference = cd_create()
        defer { cd_destroy(reference) }

        // Compare the live routing code with explicit C slots, preserving the same overlapping tails.
        let silence = [Float](repeating: 0, count: 128)
        var time = 1.0
        func play(_ zone: Int) -> ([Float], [Float]) {
            audio.configure(setup)
            XCTAssertTrue(audio.play(zone, velocity: 127, time: time))
            var left = silence
            var right = silence
            silence.withUnsafeBufferPointer {
                audio.simulate($0, at: time, scene: nil, left: &left, right: &right)
            }
            time += 128.0 / 48000
            return (left, right)
        }
        for (kit, base) in [(Kit.metal, 0), (.acoustic, 9), (.electronic, 18), (.felt, 27)] {
            setup.selectOrAddKit(kit)
            for (index, drum) in Instrument.allCases.reversed().enumerated() {
                let zone = setup.zones[index]
                var mix = Mix(drum)
                mix.level = 0.2
                mix.pan = -1
                setup.sounds[setup.activeSound].channels[zone.id] = mix
                let slot = Int32(base + drum.index)
                let route = CDRoute(
                    zone: Int32(index), sample: slot, level: mix.level, pan: -1, tuning: 0, soft: 0, hard: 1,
                    curve: 1, damping: 0)
                XCTAssertTrue(cd_play(reference, route, 127, time))
                var expected = silence
                var right = silence
                cd_output(reference, &expected, &right, 128, time + 0.0035)
                let rendered = play(index)
                XCTAssertTrue(rendered.0 == expected && rendered.1 == silence, "\(kit) \(zone.id) → \(slot)")
            }
        }

        // Put only the imported sample on the right, clear of the previous left-panned voices.
        var custom = Mix(.crash2)
        custom.pan = 1
        custom.level = 1
        custom.sample = "custom"
        setup.sounds[setup.activeSound].channels[setup.zones[0].id] = custom
        XCTAssertEqual(Array(play(0).1.prefix(4)), [0.5, -0.25, 0.125, 0])
        XCTAssertEqual(play(1).1, silence)
        setup.selectOrAddKit(.metal)
        XCTAssertEqual(play(0).1, silence)
        XCTAssertFalse(audio.running)
    }
}
