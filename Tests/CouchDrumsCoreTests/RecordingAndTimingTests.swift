import XCTest

@testable import CouchDrumsCore

#if os(macOS)
import CoreAudio
#endif

final class RecordingAndTimingTests: XCTestCase {
    func testGuidedCameraMicMixAndReplay() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let expected = try Synthetic.recordGuided(at: url)
        XCTAssertThrowsError(try Synthetic.recordGuided(at: url))
        let replay = try Replay(url: url)
        let session = replay.session
        let zones = ["snare", "hiHat", "rightKick"].flatMap { Array(repeating: $0, count: 8) }
        XCTAssertEqual(session.prompts.map(\.zone), zones)
        XCTAssertEqual(session.labels.map(\.zone), zones)
        XCTAssertEqual(session.output.map(\.zone), zones)
        XCTAssertEqual(session.quantum, 32)
        XCTAssertEqual(replay.speaker.count, replay.mic.count)
        XCTAssertEqual(replay.slopes.count, replay.mic.count)
        XCTAssertTrue(replay.speaker.contains { $0 > 0 })
        XCTAssertTrue(replay.slopes.contains { $0 > 0 })
        for (label, tap) in zip(session.labels, expected) {
            XCTAssertEqual(label.time, tap.time, accuracy: 0.0041)
            XCTAssertEqual(label.velocity, tap.velocity)
        }
        let arrival = try XCTUnwrap(session.frameArrivals)
        XCTAssertGreaterThan(arrival.count, 1000)
        XCTAssertEqual(arrival[100] - session.frameTimes[100], 0.012, accuracy: 1e-6)
        let result = try Evaluation().run(replay)
        XCTAssertEqual(Score(reference: expected, predicted: result.hits).zonedF1, 1)
        XCTAssertEqual(Score(reference: expected, predicted: session.output).zonedF1, 1)
    }

    func testSilentCuesAndUnevenResponseTimes() {
        let pattern = GuidedPattern(.couch)
        let rate = 1000.0
        var samples = [Float](repeating: 0, count: Int(rate * pattern.duration))
        samples[1750] = 0.5
        samples[6850] = 0.6
        samples[12700] = 0.7
        let labels = pattern.labels(mic: samples, rate: rate)
        XCTAssertEqual(labels.map(\.zone), ["snare", "hiHat", "rightKick"])
        XCTAssertEqual(labels.first?.time ?? 0, 1.75, accuracy: 0.004)
    }

    func testLocalENSTPathsEventsAndInvalidRows() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ENST unit \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let annotation = root.appendingPathComponent("drummer_1/annotation/unit.txt")
        let audio = root.appendingPathComponent("drummer_1/audio/wet_mix/unit.wav")
        let video = root.appendingPathComponent("video/angle 2/unit.avi")
        for file in [audio, annotation, video] {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let fixture =
            "# Generated format fixture\r\n0.400000\trc3\r\n0.125   bd\r\n0.125\tchh\r\n\r\n0.800 cr1\r\n"
        try Data(fixture.utf8).write(to: annotation)
        try Data().write(to: audio)
        XCTAssertThrowsError(try ENSTRecording(audio: audio, annotation: annotation, video: video))
        try Data().write(to: video)
        let recording = try ENSTRecording(audio: audio, annotation: annotation, video: video)
        XCTAssertEqual(recording.video, video)
        XCTAssertEqual(recording.hits.map(\.zone), ["bd", "chh", "rc3", "cr1"])
        XCTAssertEqual(recording.hits.map(\.time), [0.125, 0.125, 0.4, 0.8])
        for bad in ["-1 sd", "nan sd", "inf sd", "0.1", "0.2 sd extra", "# no events"] {
            XCTAssertThrowsError(try ENSTRecording.parse(bad))
        }
        XCTAssertThrowsError(try ENSTRecording.parse("0.2 sd\nwrong")) {
            XCTAssertEqual($0 as? ENSTRecording.Failure, .malformed(2))
        }
    }

    func testDeviceAndStreamUseOwnRatesAndSafetyIsShownOnce() throws {
        let route = HardwareLatency(
            input: try XCTUnwrap(.init(rate: 44100, device: 41, stream: 400, safety: 21)),
            output: try XCTUnwrap(.init(rate: 48000, device: 64, stream: 176, safety: 48)))
        XCTAssertEqual(route.hardware, 0.015, accuracy: 1e-9)
        XCTAssertEqual(route.safety, 21 / 44100.0 + 0.001, accuracy: 1e-9)
        XCTAssertEqual(route.estimatedRoundTrip(scheduling: 0.0035), 0.0185, accuracy: 1e-9)
        XCTAssertNil(HardwareLatency.Endpoint(rate: 0, device: 1, stream: 1, safety: 1))
    }

    #if os(macOS)
    func testCoreAudioReadsBothDefaultRoutes() throws {
        func device(_ selector: AudioObjectPropertySelector) throws -> AudioDeviceID {
            var key = AudioObjectPropertyAddress(
                mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var value: AudioDeviceID = 0
            var count: UInt32 = 4
            guard
                AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &key, 0, nil, &count, &value)
                    == noErr,
                value != kAudioObjectUnknown
            else { throw XCTSkip("Host has no default audio route") }
            return value
        }
        let mic = try device(kAudioHardwarePropertyDefaultInputDevice)
        let speaker = try device(kAudioHardwarePropertyDefaultOutputDevice)
        let actual = try XCTUnwrap(HardwareLatency.read(input: mic, output: speaker))
        XCTAssertGreaterThan(actual.input.rate, 0)
        XCTAssertGreaterThan(actual.output.rate, 0)
        XCTAssertGreaterThanOrEqual(actual.hardware + actual.safety, 0)
        XCTAssertNil(HardwareLatency.read(input: 0, output: speaker))
        XCTAssertNil(HardwareLatency.read(input: mic, output: 0))
    }
    #endif
}

extension RecordingAndTimingTests {
    func testProbeCalibrationRejectsEarlyAmbientResponse() throws {
        let calibration = try XCTUnwrap(ProbeCalibration(returns: [(0.047, 0.08), (0.049, 0.09), (0.205, 0.9)]))
        XCTAssertEqual(calibration.peakDelay, 0.049, accuracy: 1e-6)
        XCTAssertEqual(calibration.threshold, 0.0108, accuracy: 1e-6)
        XCTAssertFalse(calibration.matches(0.0003))
        XCTAssertFalse(calibration.matches(0.085))
        XCTAssertTrue(calibration.matches(0.047))
        XCTAssertNil(ProbeCalibration(returns: []))
    }
}
