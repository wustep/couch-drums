import XCTest

@testable import CouchDrumsCore

final class SessionTests: XCTestCase {
    func testTemplatesArePortable() throws {
        for setup in [Setup.couch, .desk] {
            XCTAssertEqual(try Setup.read(setup.json()), setup)
            XCTAssertEqual(setup.sounds.map(\.kit), [.metal, .acoustic, .electronic])
            XCTAssertTrue(setup.zones.allSatisfy { $0.contains($0.center) })
        }
        XCTAssertEqual(Setup.couch.zones.count, 9)
        var s = Setup.couch
        s.zones[0].id = s.zones[1].id
        XCTAssertThrowsError(try Setup.read(s.json()))
        s = .desk
        s.zones[1].points[0].x = -0.5
        XCTAssertThrowsError(try Setup.read(s.json()))
        s = .desk
        s.sounds[2].channels["snare"] = Mix(.snare)
        s.sounds[2].channels["snare"]?.sample = "missing"
        XCTAssertThrowsError(try Setup.read(s.json()))
    }
    func testGuidedTakeKeepsDistinctReferenceAndPrediction() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let recorder = try SessionRecorder(at: url, setup: .couch, rate: 1000, start: 15)
        XCTAssertEqual(recorder.pattern.prompts.count, 24)
        XCTAssertEqual(recorder.pattern.prompts[8].zone, "hiHat")
        XCTAssertEqual(recorder.pattern.prompts[16].zone, "rightKick")
        let frame = GrayFrame(width: 4, height: 4, pixels: Array(0..<16), time: 15.4)
        try recorder.append(frame, arrival: 15.45)
        var samples = [Float](repeating: 0, count: 3000)
        samples[1500] = 0.3
        samples.withUnsafeBufferPointer { recorder.append(time: 15, pcm: $0) }
        recorder.append(Hit(16.52, "ride", 110))
        _ = try recorder.finish()
        let replay = try Replay(url: url)
        XCTAssertEqual(replay.mic, samples)
        XCTAssertEqual(replay.frame(0).pixels, frame.pixels)
        XCTAssertEqual(replay.frame(0).time, 0.4, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(replay.session.frameArrivals?.first), 0.45, accuracy: 1e-6)
        XCTAssertEqual(replay.session.quantum, 64)
        XCTAssertEqual(replay.session.labels.count, 1)
        XCTAssertEqual(replay.session.labels[0].zone, "snare")
        XCTAssertEqual(replay.session.labels[0].time, 1.5, accuracy: 0.005)
        XCTAssertEqual(replay.session.output.first?.zone, "ride")
        try Data([1, 2, 3]).write(to: url.appendingPathComponent("camera.gray"))
        XCTAssertThrowsError(try Replay(url: url))
    }
    func testSensorFraming() throws {
        let packet = SensorPacket(
            .hit, code: "127413", sequence: 8, zone: "snare", instrument: .snare, velocity: 105)
        let data = try JSONEncoder().encode(packet)
        XCTAssertEqual(SensorPacket.accept(data, code: "127413"), packet)
        XCTAssertNil(SensorPacket.accept(data, code: "000000"))
        XCTAssertNil(SensorPacket.accept(Data(repeating: 1, count: 1201), code: "127413"))
        let invalid = SensorPacket(.hit, code: "127413", zone: "ride", velocity: 130)
        XCTAssertNil(SensorPacket.accept(try JSONEncoder().encode(invalid), code: "127413"))
    }
    func testScoringDoesNotReuseHits() {
        let actual = [Hit(1, "kick", 100), Hit(1, "snare", 78), Hit(2, "ride", 120)]
        let guess = [Hit(1.01, "snare", 89), Hit(2.001, "kick", 112), Hit(2.005, "kick", 100)]
        let score = Score(reference: actual, predicted: guess)
        XCTAssertEqual(score.matched, 2)
        XCTAssertEqual(score.correctZone, 1)
        XCTAssertEqual(score.f1, 2.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(score.accuracy, 0.5)
    }
    func testEndToEndSyntheticAblation() throws {
        let replay = try Synthetic.scene(0)
        let result = try Evaluation().run(replay)
        let raw = try Evaluation(rejectBleed: false).run(replay)
        let score = Score(reference: replay.session.labels, predicted: result.hits)
        XCTAssertEqual(replay.session.labels.count, 64)
        XCTAssertGreaterThan(score.f1, 0.82)
        XCTAssertGreaterThan(score.accuracy, 0.76)
        XCTAssertLessThan(result.hits.count, raw.hits.count)
        XCTAssertTrue(result.audioCosts.count > 1000 && result.videoCosts.count > 500)
    }
}
