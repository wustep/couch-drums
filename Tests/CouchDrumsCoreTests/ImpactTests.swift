import XCTest

@testable import CouchDrumsCore

final class ImpactTests: XCTestCase {
    func testAccelerateAgreesWithTrainingConvolution() {
        XCTAssertEqual(ImpactWeights.kernel.count, 7 * 7 * 4 * 16)
        XCTAssertEqual(ImpactWeights.bias.count, 16)
        XCTAssertEqual(ImpactWeights.output.count, 16)
        var cells = [SIMD4<Float>](repeating: .zero, count: 240)
        cells[91] = SIMD4(1, 2, 3, 4)
        cells[0] = SIMD4(4, 0, 2, 1)
        let p = ImpactLocator.infer(cells)
        // NumPy sliding_window_view, including the zero-padded top left.
        XCTAssertEqual(p.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertEqual(p[0], 0.01047655, accuracy: 0.000001)
        XCTAssertEqual(p[2], 0.02561521, accuracy: 0.000001)
        XCTAssertEqual(p[91], 0.00244673, accuracy: 0.000001)
        XCTAssertEqual(p[110], 0.00855044, accuracy: 0.000001)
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
        XCTAssertEqual(locator.density.count, 240)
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
