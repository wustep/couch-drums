import XCTest

@testable import CouchDrumsCore

final class ImpactTests: XCTestCase {
    func testAccelerateAgreesWithTrainingConvolution() {
        XCTAssertEqual(ContactNetworkWeights.values.count, 43968)
        var cells = [SIMD8<Float>](repeating: .zero, count: 960)
        for i in 0..<(cells.count * 8) {
            cells[i / 8][i % 8] = Float((i * 37 + 11) % 103) / 53
        }
        let p = ImpactLocator.infer(cells)
        // PyTorch reference after batch-norm folding and binary16 round-trip.
        XCTAssertEqual(p.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertEqual(p.firstIndex(of: p.max()!), 142)
        XCTAssertEqual(p[142], 0.00851655, accuracy: 0.000001)
        XCTAssertEqual(p[0], 0.000085615, accuracy: 0.0000001)
        XCTAssertEqual(p[3], 0.000241318, accuracy: 0.0000001)
    }

    func testSignedChannelsShareContrastScale() {
        var a = [UInt8](repeating: 100, count: 320 * 180)
        let b = a
        a[0] = 115
        a[7 * 320 + 7] = 85
        a[8 * 320 + 8] = 124
        let v = ImpactLocator.features(width: 320, height: 180, a, b, b, b)
        XCTAssertEqual(v[0][0], sqrt(240), accuracy: 0.0001)
        XCTAssertEqual(v[0][4], sqrt(240), accuracy: 0.0001)
        XCTAssertEqual(v[41][0], sqrt(480), accuracy: 0.0001)
        XCTAssertEqual(v[41][2], 0)
        XCTAssertEqual(v[41][4], 0)
    }

    func testContactRequiresMotionAndContinuousHistory() {
        func frame(_ n: Int, change: Bool = false) -> GrayFrame {
            var image = [UInt8](repeating: 60, count: 60 * 36)
            if change { image[340] = 245 }
            return GrayFrame(width: 60, height: 36, pixels: image, time: Double(n) / 30)
        }
        var locator = ImpactLocator()
        for n in 1...7 { locator.advance(frame(n), previous: frame(n - 1)) }
        XCTAssertTrue(locator.density.isEmpty)
        locator.advance(frame(8, change: true), previous: frame(7))
        XCTAssertEqual(locator.density.count, 960)
        locator.advance(frame(26, change: true), previous: frame(25))
        XCTAssertTrue(locator.density.isEmpty)
    }

    func testStarterAndAcousticEvidenceSurviveRemapping() throws {
        var kit = try Setup.read(Setup.starter.json())
        XCTAssertEqual(kit.zones.count, 5)
        XCTAssertEqual(Set(kit.zones.map(\.id)).count, 5)
        let sounds = try (0...1).map { i in
            try XCTUnwrap(SurfaceSignature(samples: ModalImpacts.render(surface: i, seed: 123), rate: 48000))
        }
        for i in sounds.indices {
            kit.zones[i].acoustic = try XCTUnwrap(SurfaceSignature.learn(Array(repeating: sounds[i], count: 6)))
        }
        let vote: [Int: Float] = [0: 0.8, 1: 0.79]
        let focus = Focus([0], evidence: vote)
        XCTAssertEqual(sounds[1].combine(focus, zones: kit.zones), 1)
        XCTAssertEqual(kit.surfaceRoutes(focus: focus, signature: sounds[1]), [0])
        kit.useSurfaceAudio = true
        XCTAssertEqual(kit.surfaceRoutes(focus: focus, signature: sounds[1]), [1])
        XCTAssertEqual(kit.surfaceRoutes(focus: Focus([0, 1], evidence: vote), signature: sounds[1]), [0, 1])
        XCTAssertEqual(kit.surfaceRoutes(focus: Focus([0], directContact: true, evidence: vote), signature: sounds[1]), [0])
        kit.zones.swapAt(0, 1)
        for i in kit.zones.indices {
            kit.zones[i].instrument = .leftKick
            kit.zones[i].name = "Other"
            kit.zones[i].id = "new-\(i)"
        }
        XCTAssertEqual(kit.surfaceRoutes(focus: Focus([1], evidence: [1: 0.8, 0: 0.79]), signature: sounds[1]), [0])
    }
}
