import DrumDSP
import XCTest

@testable import CouchDrumsCore

final class BankPreparationTests: XCTestCase {
    private func mask(_ slots: Int...) -> UInt64 {
        slots.reduce(0) { $0 | (UInt64(1) << $1) }
    }

    private func route(_ slot: Int32, level: Float = 1) -> CDRoute {
        CDRoute(zone: 0, sample: slot, level: level, pan: -1, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
    }

    private func render(_ bank: OpaquePointer, at time: Double) -> [Float] {
        var left = [Float](repeating: 0, count: 128)
        var right = left
        cd_output(bank, &left, &right, 128, time)
        XCTAssertTrue(right.allSatisfy { $0 == 0 })
        return left
    }

    func testEmptyMaskIsANoOpAndInvalidMasksDoNotPartiallyPrepare() {
        let bank = cd_createEmpty()
        defer { cd_destroy(bank) }
        XCTAssertEqual(cd_preparedSounds(bank), 0)
        XCTAssertTrue(cd_prepareSounds(bank, 0))
        XCTAssertFalse(cd_play(bank, route(0), 100, 1))
        XCTAssertFalse(cd_play(bank, route(35), 100, 1))
        XCTAssertFalse(cd_prepareSounds(bank, mask(0, 36)))
        XCTAssertEqual(cd_preparedSounds(bank), 0)
        XCTAssertTrue(cd_prepareSounds(bank, mask(0, 35)))
        XCTAssertFalse(cd_prepareSounds(bank, mask(1, 63)))
        XCTAssertTrue(cd_prepareSounds(bank, 0))
        XCTAssertEqual(cd_preparedSounds(bank), mask(0, 35))
        XCTAssertFalse(cd_play(bank, route(1), 100, 1))
        XCTAssertFalse(cd_focus(bank, route(0), route(1)))
        XCTAssertFalse(cd_scene(bank, CDChord(a: route(0), b: route(35), c: route(1))))
        XCTAssertFalse(cd_routeImpact(bank, route(1), 1, 1, 0.5))
        var unused = route(1)
        unused.zone = -1
        XCTAssertTrue(cd_focus(bank, route(0), unused))
        XCTAssertTrue(render(bank, at: 1).allSatisfy { $0 == 0 })
        var event = CDEvent()
        XCTAssertFalse(cd_poll(bank, &event))
    }

    func testWarmingPreservesRingingTailsAndRoundRobinAcrossVelocityLayers() {
        let eager = cd_create()
        let selective = cd_createEmpty()
        defer {
            cd_destroy(eager)
            cd_destroy(selective)
        }
        XCTAssertEqual(cd_preparedSounds(eager), (UInt64(1) << 36) - 1)
        XCTAssertTrue(cd_prepareSounds(selective, mask(2)))
        var time = 1.0
        func compareBlock() {
            let reference = render(eager, at: time)
            XCTAssertTrue(reference.contains { abs($0) > 0.0001 })
            XCTAssertTrue(render(selective, at: time) == reference, "Different PCM at \(time)")
            time += 128.0 / 48000
        }
        for velocity in [Int32(32), 72, 117] {
            // Four strikes cross the three-alternate wrap in each layer.
            for _ in 0..<4 {
                for bank in [eager, selective] {
                    XCTAssertTrue(cd_play(bank, route(2, level: 0.15), velocity, time))
                }
                compareBlock()
                // First add a new slot mid-tail, then repeatedly request the same pair.
                XCTAssertTrue(cd_prepareSounds(selective, mask(2, 35)))
                compareBlock()
            }
        }
        for bank in [eager, selective] {
            cd_prepare(bank, 48000, 48000)
            XCTAssertTrue(cd_play(bank, route(35), 127, time))
        }
        XCTAssertEqual(cd_preparedSounds(selective), mask(2, 35))
        compareBlock()
    }

    func testImportedSlotPlaysWithoutPreparingAnyBuiltIn() {
        let bank = cd_createEmpty()
        defer { cd_destroy(bank) }
        var pcm: [Float] = [0.5, -0.25, 0.125, 0]
        let imported = cd_import(bank, &pcm, 4, 48000)
        XCTAssertGreaterThanOrEqual(imported, 36)
        cd_prepare(bank, 48000, 48000)
        XCTAssertTrue(cd_play(bank, route(imported), 127, 1))
        XCTAssertEqual(Array(render(bank, at: 1).prefix(4)), pcm)
        XCTAssertEqual(cd_preparedSounds(bank), 0)
    }

    func testConfigureAccumulatesOnlyActiveRoutesAndDeduplicatesRemaps() {
        let audio = DrumAudio()
        XCTAssertEqual(audio.preparedSounds, 0)
        var setup = Setup.starter
        audio.configure(setup)
        let starter = mask(1, 2, 3, 4, 5)
        XCTAssertEqual(audio.preparedSounds, starter)

        setup.selectOrAddKit(.felt)
        let felt = setup.activeSound
        setup.sounds[felt].channels["rightKick"] = Mix(.crash2)
        setup.sounds[felt].channels["hiHat"] = Mix(.crash2)
        setup.sounds[felt].channels["removed-zone"] = Mix(.ride)
        audio.configure(setup)
        let combined = starter | mask(29, 30, 31, 35)
        XCTAssertEqual(audio.preparedSounds, combined)
        for zone in setup.zones.indices { XCTAssertTrue(audio.play(zone, time: 1)) }
        setup.selectOrAddKit(.metal)
        audio.configure(setup)
        XCTAssertEqual(audio.preparedSounds, combined)
        XCTAssertFalse(audio.running)
    }

    func testLoadedOverrideKeepsItsUnderlyingInstrumentColdUntilRemoved() throws {
        // Four samples of mono, 16-bit PCM in a 48 kHz WAV container.
        let wav = Data([
            82, 73, 70, 70, 44, 0, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32,
            16, 0, 0, 0, 1, 0, 1, 0, 128, 187, 0, 0, 0, 119, 1, 0, 2, 0, 16, 0,
            100, 97, 116, 97, 8, 0, 0, 0, 0, 64, 0, 224, 0, 16, 0, 0,
        ])
        let audio = DrumAudio()
        var setup = Setup(name: "One pad", zones: [Setup.starter.zones[0]])
        setup.samples["custom"] = wav
        var mix = Mix(.crash2)
        mix.sample = "custom"
        setup.sounds[0].channels[setup.zones[0].id] = mix
        try audio.load(setup)
        audio.configure(setup)
        XCTAssertTrue(audio.play(0, time: 1))
        XCTAssertEqual(audio.preparedSounds, 0)

        mix.sample = nil
        setup.sounds[0].channels[setup.zones[0].id] = mix
        audio.configure(setup)
        XCTAssertEqual(audio.preparedSounds, mask(8))
        XCTAssertFalse(audio.running)
    }
}
