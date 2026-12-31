import XCTest

@testable import CouchDrumsCore

final class EnsembleTests: XCTestCase {
    private func frame(_ pads: [Int], at time: Double = 1.0 / 60) -> GrayFrame {
        var pixels = [UInt8](repeating: 36, count: 160 * 96)
        for pad in pads {
            let x = [27, 80, 133][pad]
            // Broad hand silhouettes force the crowded-scene route.
            for y in 23..<41 {
                for column in (x - 16)..<(x + 16) { pixels[y * 160 + column] = 186 }
            }
        }
        return GrayFrame(width: 160, height: 96, pixels: pixels, time: time)
    }

    private func gesture(_ pads: [Int]) -> SceneMotion {
        var scene = SceneMotion()
        scene.advance(frame(pads), previous: frame([], at: 0), exposure: 0)
        return scene
    }

    private func learned() throws -> Setup {
        var kit = Setup.desk
        kit.anchor = false
        kit.zones = Array(kit.zones.prefix(3))
        for i in kit.zones.indices {
            var guide = SurfaceGuide()
            // The middle hand is much softer during play than in the guide.
            let example = gesture([i]).vector.map { i == 1 ? 2.5 * $0 : $0 }
            for tap in 0..<6 { guide.observe(time: Double(tap), signature: nil, vector: example) }
            guide.apply(to: &kit.zones[i])
            XCTAssertNotNil(kit.zones[i].visual)
        }
        return kit
    }

    func testExistingGuidesSurviveSwitchingAndReset() throws {
        let original = try learned()
        let data = try original.json()
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("ensemble"))
        var setup = try Setup.read(data)
        XCTAssertNil(setup.ensemble)
        setup.ensemble = true
        setup.chordResponse = .open
        let saved = try Setup.read(setup.json())
        XCTAssertEqual(saved, setup)
        XCTAssertEqual(saved.zones, original.zones)
        setup.resetControls()
        XCTAssertNil(setup.ensemble)
        XCTAssertNil(setup.chordResponse)
    }

    func testBalancedRecoversSoftHandWithoutMovingTheOnset() throws {
        var kit = try learned()
        let first = frame([], at: 0)
        let second = frame([0, 1])
        let live = LiveAnalyzer(kit)
        func run(_ setup: Setup) throws -> Trial {
            var session = Session(setup: setup, rate: 48000)
            session.width = first.width
            session.height = first.height
            session.frameTimes = [first.time, second.time]
            var mic = [Float](repeating: 0, count: 2400)
            mic[960] = 0.65
            let take = try Replay(session: session, frames: Data(first.pixels + second.pixels), mic: mic)
            _ = live.reset(setup)
            _ = live.analyze(first, arrival: first.time)
            let delivered = live.analyze(second, arrival: second.time).1.scene
            let trial = try Evaluation().run(take)
            XCTAssertEqual(trial.proposals, [delivered])
            return trial
        }
        let baseline = try run(kit)
        XCTAssertEqual(baseline.hits.map(\.zone), [kit.zones[0].id])
        kit.ensemble = true
        let richer = try run(kit)
        XCTAssertEqual(richer.onsets, baseline.onsets)
        XCTAssertEqual(richer.hits.map(\.zone), [kit.zones[0].id, kit.zones[1].id])
        XCTAssertTrue(richer.hits.allSatisfy { $0.time == baseline.onsets.first })
        kit.chordResponse = .strict
        XCTAssertEqual(try run(kit).hits, baseline.hits)
        kit.ensemble = false
        kit.chordResponse = .open
        XCTAssertEqual(try run(kit).hits, baseline.hits)
    }

    func testMovingArmExplainedByPrimaryDoesNotDoubleTrigger() throws {
        var kit = try learned()
        // A single large learned gesture sweeps through the second zone.
        // Its local motion alone could also look like a tap in that zone.
        let sweep = gesture([0, 1, 2])
        kit.zones[0].visual = try XCTUnwrap(VisualProfile(examples: [sweep.vector]))
        kit.zones[1].visual = try XCTUnwrap(VisualProfile(examples: [gesture([1]).vector]))
        kit.zones.removeLast()
        XCTAssertEqual(kit.chordPartners(for: 0), [kit.zones[1].name])
        let sources = LocalSource.learn(kit.zones)
        let match = sweep.locate(kit.zones, fallback: [], sources: sources, lag: 0, ensemble: .open)
        XCTAssertGreaterThan(sources[1].score(sweep.vector, history: 0, locality: 1).attack, 0.22)
        XCTAssertEqual(match.zones, [0])
    }

    func testNoAdditionalVoiceFromHistoryOrAnIneligibleGuide() throws {
        var kit = try learned()
        let chord = gesture([0, 1, 2])
        func notes(_ scene: SceneMotion) -> [Int] {
            scene.locate(
                kit.zones, fallback: [], sources: LocalSource.learn(kit.zones),
                lag: 0, ensemble: .open
            ).zones
        }
        XCTAssertEqual(Set(notes(chord)), [0, 1, 2])
        XCTAssertEqual(notes(gesture([0])), [0])
        var stopped = chord
        stopped.advance(frame([0, 1, 2], at: 2.0 / 60), previous: frame([0, 1, 2]), exposure: 0)
        XCTAssertLessThanOrEqual(notes(stopped).count, 1)
        XCTAssertEqual(kit.chordPartners(for: 0), [kit.zones[1].name, kit.zones[2].name])
        kit.zones[2].cameraOnly = true
        XCTAssertEqual(Set(notes(chord)), [0, 1])
        kit.zones[1].points = kit.zones[0].points
        XCTAssertTrue(kit.chordPartners(for: 0).isEmpty)
        XCTAssertEqual(notes(chord).count, 1)
        kit.zones[1].points = Setup.desk.zones[1].points
        kit.zones[1].visual = kit.zones[0].visual
        XCTAssertTrue(kit.chordPartners(for: 0).isEmpty)
        XCTAssertEqual(notes(chord).count, 1)
    }
}
