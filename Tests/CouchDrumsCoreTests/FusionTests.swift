import DrumDSP
import XCTest

@testable import CouchDrumsCore

final class FusionTests: XCTestCase {
    func testGuardBlockDoesNotHideSecondHalfOfQuietAttack() throws {
        var detector = OnsetDetector(threshold: 0.04)
        func feed(_ value: Float, _ block: Int) -> Onset? {
            let x = [Float](repeating: value, count: 32)
            return x.withUnsafeBufferPointer {
                detector.process($0, time: Double(block * 32) / 48000, rate: 48000)
            }
        }
        XCTAssertNil(feed(0.012, 0))
        XCTAssertNil(feed(0.035, 1))
        XCTAssertEqual(try XCTUnwrap(feed(0.056, 2)).time, 64.0 / 48000, accuracy: 1e-9)
        XCTAssertNil(feed(0.080, 3))
    }

    func testQuietSharpStrikeThroughBassBleed() {
        func passes(_ edge: Float) -> Bool {
            var detector = OnsetDetector()
            var x = [Float](repeating: 0, count: 32)
            x[3] = 0.11
            return x.withUnsafeBufferPointer {
                detector.process($0, time: 1, rate: 48000, reference: 0.2, slopeReference: edge)
            } != nil
        }
        XCTAssertTrue(passes(0.03))
        XCTAssertFalse(passes(0.13))
        XCTAssertFalse(passes(.infinity))
    }

    func testThreeRoutesReachRenderInSameQuantum() {
        let s = cd_create()
        defer { cd_destroy(s) }
        func route(_ zone: Int32) -> CDRoute {
            CDRoute(zone: zone, sample: 2, level: 0.5, pan: 0, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
        }
        let visual = CDChord(a: route(0), b: route(1), c: route(2))
        XCTAssertTrue(cd_scene(s, visual))
        var x = [Float](repeating: 0, count: 32)
        x[4] = 0.5
        cd_input(s, &x, 32, 1)
        var right = x
        cd_output(s, &x, &right, 32, 1.003)
        var event = CDEvent()
        var zones: [Int32] = []
        while cd_poll(s, &event) {
            XCTAssertEqual(event.output, 1.003)
            XCTAssertEqual(event.velocity, 37)
            zones.append(event.zone)
        }
        XCTAssertEqual(zones, [0, 1, 2])
        XCTAssertEqual(cd_dropped(s), 0)
    }

    func testDescendingTipBeatsShaftAndRetreat() {
        var setup = Setup.desk
        setup.anchor = false
        let tracker = MotionTracker(setup)
        func frame(_ i: Int, _ bottom: Int?) -> MotionResult {
            var image = [UInt8](repeating: 32, count: 160 * 100)
            if let bottom {
                for y in (bottom - 28)...bottom { for x in 41...44 { image[y * 160 + x] = 225 } }
            }
            return tracker.process(GrayFrame(width: 160, height: 100, pixels: image, time: Double(i) / 60))
        }
        _ = frame(0, nil)
        _ = frame(1, 57)
        let landing = frame(2, 70)
        XCTAssertEqual(landing.scene.zones, [3])
        XCTAssertEqual(landing.strikes.map(\.zone), [3])
        XCTAssertTrue(frame(3, 59).strikes.isEmpty)
        XCTAssertTrue(frame(4, nil).strikes.isEmpty)
    }

    func testAllSurfacesWithRapidContactsAndLag() throws {
        for variant in 0..<3 {
            let replay = try Synthetic.scene(variant)
            func score(_ replay: Replay, delay: Double = 0, frames: Int = 64) throws -> Score {
                var pipeline = Evaluation(delay: delay)
                pipeline.quantum = frames
                return Score(reference: replay.session.labels, predicted: try pipeline.run(replay).hits)
            }
            for quantum in [32, 64] {
                let result = try score(replay, frames: quantum)
                XCTAssertGreaterThan(result.zonedF1, 0.92)
                XCTAssertLessThan(result.velocityMAE, 18)
            }
            let late = try score(replay, delay: 0.05)
            XCTAssertGreaterThan(late.accuracy, 0.78)
            var silent = replay
            silent.session.setup.trigger = .camera
            silent.mic = []
            let camera = try score(silent)
            XCTAssertGreaterThan(camera.precision, 0.78)
            XCTAssertGreaterThan(camera.recall, 0.82)
            let feet = camera.pairs.filter { $0.reference.zone == "rightKick" }
            XCTAssertGreaterThanOrEqual(feet.filter { $0.prediction?.zone == "rightKick" }.count, 6)
        }
    }
}

extension FusionTests {
    func testCameraOnlyTipCannotRetriggerThroughMic() {
        var setup = Setup.desk
        setup.zones[4].cameraOnly = true
        let tracker = MotionTracker(setup)
        func frame(_ y: Int) -> GrayFrame {
            var pixels = [UInt8](repeating: 32, count: 160 * 100)
            if y > 0 { for j in (y - 6)...y { for i in 108...115 { pixels[j * 160 + i] = 212 } } }
            return GrayFrame(width: 160, height: 100, pixels: pixels, time: Double(y) / 3000)
        }
        _ = tracker.process(frame(0))
        let hit = tracker.process(frame(70))
        XCTAssertEqual(hit.strikes.map(\.zone), [4])
        XCTAssertEqual(hit.scene, Focus([]))
    }

    func testReplayingIrregularPairsDoesNotNeedAnnotations() throws {
        var replay = try Synthetic.scene(1, challenge: true)
        let labels = replay.session.labels
        replay.session.labels = []
        replay.session.output = []
        let hits = try Evaluation().run(replay).hits
        let result = Score(reference: labels, predicted: hits)
        XCTAssertEqual(labels.count, 64)
        XCTAssertEqual(Set(labels.map(\.time)).count, 48)
        XCTAssertGreaterThan(result.zonedF1, 0.95)
        XCTAssertLessThan(result.velocityMAE, 23)
    }

    func testRecorderAlignsSpeakerSlopeAcrossGaps() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let recorder = try SessionRecorder(at: url, setup: .desk, rate: 1000, start: 10)
        try recorder.append(GrayFrame(width: 2, height: 2, pixels: [1, 2, 3, 4], time: 10))
        let mic: [Float] = [0.2, 0.21, 0.22]
        let speaker: [Float] = [0.4, 0.5, 0.6]
        let edges: [Float] = [0.01, 0.02, 0.03]
        mic.withUnsafeBufferPointer { samples in
            speaker.withUnsafeBufferPointer { peaks in
                edges.withUnsafeBufferPointer { slopes in
                    recorder.append(time: 10.002, pcm: samples, reference: peaks, slope: slopes)
                }
            }
        }
        _ = try recorder.finish()
        let replay = try Replay(url: url)
        XCTAssertEqual(replay.slopes, [0, 0] + edges)
        XCTAssertEqual(replay.speaker, [0, 0] + speaker)
    }
}
