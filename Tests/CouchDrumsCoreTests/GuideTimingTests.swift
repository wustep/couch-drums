import XCTest

@testable import CouchDrumsCore

/// Drive the live analyzer and the six-tap guide with generated pictures.
final class GuideTimingTests: XCTestCase {
    private let setup = Setup.tablePair
    private let interval = 0.04

    /// What moves in the pictures around one tap.
    private enum Motion {
        /// The struck hand moves slightly, three pictures early. The last
        /// picture shows the other hand for three taps, then the struck one,
        /// so averaged over the guide both pads look the same.
        case earlier
        /// The struck hand is the last thing to move.
        case current
        /// The struck hand moves early, and the last picture always shows the
        /// same motion on the other pad. A guide can learn that motion.
        case distinct
    }

    private func paint(_ pixels: inout [UInt8], _ x: Range<Int>, _ y: Range<Int>, by amount: UInt8) {
        for row in y { for column in x { pixels[row * 160 + column] ^= amount } }
    }

    private func pad(_ i: Int) -> Range<Int> {
        let edges = setup.zones[i].points.map(\.x)
        return Int(edges.min()! * 160) + 4..<Int(edges.max()! * 160) - 4
    }

    private func learn(_ pad: Int, _ motion: Motion, start: Double, with timing: inout GuideTiming,
                       in kit: inout Setup, taps: Int = 6, save: Bool = true) {
        let camera = LiveAnalyzer(kit)
        camera.collect(pad)
        timing.begin(pad)
        var guide = SurfaceGuide()
        var pixels = [UInt8](repeating: 30, count: 160 * 96)
        for n in 0..<taps {
            let tap = start + Double(n) * 0.5
            for back in (0...5).reversed() {
                let struck = self.pad(pad), other = self.pad(1 - pad)
                switch (motion, back) {
                case (.current, 0), (.distinct, 2): paint(&pixels, struck, 40..<62, by: 96)
                case (.earlier, 3): paint(&pixels, struck, 70..<72, by: 32)
                case (.earlier, 0):
                    paint(&pixels, n < 3 ? other : struck, 30..<54, by: 96)
                case (.distinct, 0): paint(&pixels, other, 40..<62, by: 96)
                default: break
                }
                let time = tap - 0.002 - Double(back) * interval
                let frame = GrayFrame(width: 160, height: 96, pixels: pixels, time: time)
                let (_, result, _) = camera.analyze(frame, arrival: time)
                timing.append(capture: time, delivery: time, side: result.pairSide)
            }
            let sound = SurfaceSignature(samples: ModalImpacts.render(surface: pad, seed: UInt32(n)), rate: 48_000)
            let count = guide.count
            guide.observe(time: tap, signature: sound, camera: camera, deadline: tap)
            if guide.count > count { timing.tap(at: tap) }
        }
        guard save, guide.complete else { return }
        XCTAssertTrue(guide.relearn(&kit.zones[pad]))
        timing.finish(guide)
    }

    private func guided(_ motion: Motion, order: [Int] = [0, 1]) throws -> (GuideTiming, Setup) {
        var timing = try XCTUnwrap(GuideTiming(setup: setup))
        var kit = setup
        for (n, pad) in order.enumerated() {
            XCTAssertNil(PairTimingTrial(setup: kit, guide: timing), "One pad cannot justify an offer")
            learn(pad, motion, start: 10 + Double(n) * 5, with: &timing, in: &kit)
        }
        return (timing, kit)
    }

    func testOffersTheEarlierPictureInEitherLearningOrder() throws {
        for order in [[0, 1], [1, 0]] {
            let (timing, kit) = try guided(.earlier, order: order)
            let trial = try XCTUnwrap(PairTimingTrial(setup: kit, guide: timing))
            XCTAssertEqual(trial.framesBack, 3)
            XCTAssertEqual(trial.earlierCorrect, 8)
            XCTAssertNil(trial.baseline)
        }
    }

    func testStaysQuietWhenTheLatestPictureIsRight() throws {
        let (timing, kit) = try guided(.current)
        XCTAssertNil(PairTimingTrial(setup: kit, guide: timing))
    }

    /// Timing votes alone would fire here. The guides learned a motion that
    /// already tells the pads apart, as they did on the wood recording.
    func testStaysQuietWhenTheLearnedGuidesAlreadyWork() throws {
        let (timing, kit) = try guided(.distinct)
        XCTAssertNil(PairTimingTrial(setup: kit, guide: timing))
    }

    func testEvidenceExpiresWithTheSetupItDescribes() throws {
        let (timing, kit) = try guided(.earlier)
        var moved = kit
        moved.zones[0].points[0].x += 0.01
        XCTAssertFalse(timing.describes(moved))
        XCTAssertNil(PairTimingTrial(setup: moved, guide: timing))
        var ensemble = kit
        ensemble.ensemble = true
        XCTAssertNil(PairTimingTrial(setup: ensemble, guide: timing))
        XCTAssertNil(GuideTiming(setup: ensemble))
        XCTAssertNil(GuideTiming(setup: .couch))
        var forgotten = kit
        forgotten.zones[1].forgetGuide()
        XCTAssertTrue(timing.describes(forgotten))
        XCTAssertNil(PairTimingTrial(setup: forgotten, guide: timing))
    }

    func testRetakesReplaceOnlyTheirOwnPad() throws {
        var (timing, kit) = try guided(.earlier)
        // A cancelled retake leaves the saved guide and its evidence in place.
        learn(1, .current, start: 30, with: &timing, in: &kit, taps: 3, save: false)
        XCTAssertNotNil(PairTimingTrial(setup: kit, guide: timing))
        // A finished one replaces them.
        learn(1, .current, start: 40, with: &timing, in: &kit)
        XCTAssertNil(PairTimingTrial(setup: kit, guide: timing))
    }

    /// The guide can start a trial. Only the same-tap comparison can keep it.
    func testGuideOfferStillNeedsAGainOnBothPadsOnTheSameTaps() throws {
        let (timing, kit) = try guided(.earlier)
        let trial = try XCTUnwrap(PairTimingTrial(setup: kit, guide: timing))
        let pattern = try XCTUnwrap(GuidedPattern(pair: kit.zones[0], and: kit.zones[1]))
        func flipped(_ wrong: Set<Int>) -> [Hit] {
            pattern.prompts.enumerated().map { i, cue in
                var hit = cue
                if wrong.contains(i) { hit.zone = kit.zones.first { $0.id != cue.zone }!.id }
                return hit
            }
        }
        func canKeep(usual: Set<Int>, earlier: Set<Int>, extra: [Hit] = []) -> Bool {
            guard let comparison = PairTimingComparison(
                pattern: pattern, played: flipped(earlier) + extra, uncorrected: flipped(usual) + extra,
                elapsed: pattern.duration)
            else { return false }
            return trial.canKeep(comparison)
        }
        XCTAssertTrue(canKeep(usual: Set(0..<8), earlier: []))
        XCTAssertFalse(canKeep(usual: [], earlier: []), "Nothing changed")
        XCTAssertFalse(canKeep(usual: [], earlier: [1, 5]), "Wood-like regression")
        let first = Set(pattern.prompts.indices.filter { pattern.prompts[$0].zone == kit.zones[0].id })
        XCTAssertFalse(canKeep(usual: first, earlier: []), "Only one pad improved")
        XCTAssertFalse(canKeep(usual: Set(0..<8), earlier: Set(first.prefix(2))), "Two of four is not enough")
        let rest = Hit(pattern.duration - 1, kit.zones[0].id, 70)
        XCTAssertFalse(canKeep(usual: Set(0..<8), earlier: [], extra: [rest]), "A note during the rest")
    }
}
