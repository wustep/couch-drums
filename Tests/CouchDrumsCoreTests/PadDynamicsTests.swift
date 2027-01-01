import DrumDSP
import XCTest
@testable import CouchDrumsCore

final class PadDynamicsTests: XCTestCase {
    func testOldPreferencesAndFixedPadsKeepTheirVelocity() throws {
        var old = StudioPreferences()
        old.bpm = 93
        old.mirrored = true
        let saved = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("padDynamics"))
        let restored = StudioPreferences.restore(saved)
        XCTAssertEqual(restored, old)
        XCTAssertEqual(restored.padResponse, .fixed)
        for x in [-0.1, 0.25, 0.7, 1.1] {
            for y in [0.0, 0.5, 1.0] { XCTAssertEqual(restored.padResponse.velocity(x: x, y: y), 100) }
        }
        for mode in PadDynamics.allCases {
            var p = restored
            p.padResponse = mode
            XCTAssertFalse(p.routeDiffers(from: old))
            XCTAssertEqual(StudioPreferences.restore(try JSONEncoder().encode(p)), p)
            XCTAssertEqual(mode.velocity(x: .infinity, y: 0.5), 100)
            XCTAssertEqual(mode.velocity(x: 0.4, y: .nan), 100)
        }
    }

    func testHeightHasReachableExtremesAndStableCenter() {
        let values = (0...100).map { PadDynamics.height.velocity(x: 0.7, y: Double($0) / 100) }
        XCTAssertEqual(values[10], 127)
        XCTAssertEqual(values[50], 100)
        XCTAssertEqual(values[90], 32)
        XCTAssertEqual(values, values.sorted(by: >))
        XCTAssertEqual(PadDynamics.height.velocity(x: 0.1, y: 0.72), values[72])
        XCTAssertEqual(PadDynamics.height.velocity(x: 0, y: -1), 127)
        XCTAssertEqual(PadDynamics.height.velocity(x: 0, y: 2), 32)
    }

    func testCenterRespondsEquallyInEachDirection() {
        let mode = PadDynamics.center
        for i in 0...50 {
            let d = Double(i) / 100
            let v = mode.velocity(x: 0.5 - d, y: 0.5)
            XCTAssertEqual(mode.velocity(x: 0.5, y: 0.5 + d), v)
            XCTAssertTrue((32...127).contains(v))
        }
        XCTAssertEqual(mode.velocity(x: 0.5, y: 0.5), 127)
        XCTAssertEqual(mode.velocity(x: 0.25, y: 0.5), 100)
        XCTAssertEqual(mode.velocity(x: 1, y: 1), 32)
    }

    func testShortcutOrderTracksTheDisplayedLayoutAndDuplicateInstruments() {
        var setup = Setup.couch
        XCTAssertEqual(setup.padOrder.map { setup.zones[$0].instrument },
                       [.crash1, .ride, .crash2, .hiHat, .rackTom, .floorTom, .leftKick, .snare, .rightKick])
        setup.zones.reverse()
        for i in setup.zones.indices { setup.zones[i].instrument = .snare }
        XCTAssertEqual(setup.padOrder, Array(setup.zones.indices))
    }

    func testOverlappingFingersKeepIndividualVelocitiesInTheMixer() {
        let kit = cd_create()
        defer { cd_destroy(kit) }
        cd_prepare(kit, 48_000, 48_000)
        var route = CDRoute(zone: 1, sample: 2, level: 1, pan: 0, tuning: 0, soft: 0.01, hard: 0.2, curve: 1, damping: 0)
        // Two fingers on the same pad and a third on another pad before
        // the next callback. Render to memory without opening a device.
        for (i, y) in [0.95, 0.5, 0.05].enumerated() {
            if i == 2 { route.zone = 2 }
            let velocity = PadDynamics.height.velocity(x: 0.5, y: y)
            XCTAssertTrue(cd_play(kit, route, Int32(velocity), 1))
        }
        var left = [Float](repeating: 0, count: 64)
        var right = left
        cd_output(kit, &left, &right, 64, 1)
        var event = CDEvent()
        for (zone, velocity): (Int32, Int32) in [(1, 32), (1, 100), (2, 127)] {
            XCTAssertTrue(cd_poll(kit, &event))
            XCTAssertEqual(event.zone, zone)
            XCTAssertEqual(event.velocity, velocity)
            XCTAssertFalse(event.mic)
        }
        XCTAssertFalse(cd_poll(kit, &event))
        XCTAssertTrue(left.contains { $0 != 0 })
    }
}
