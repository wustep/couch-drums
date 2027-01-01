@testable import CouchDrumsCore
import XCTest

/// A take that fails or stops too early must not leave an unreadable folder in Documents.
final class UnfinishedTakeTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "Unfinished-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private var saved: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }
    private func recorder(_ exercise: SessionRecorder.Exercise) throws -> SessionRecorder {
        try SessionRecorder(at: folder.appending(path: "Take.drumsession"), setup: .tablePair, rate: 48000, start: 10,
                            exercise: exercise)
    }
    private var exercises: [SessionRecorder.Exercise] {
        let pads = Setup.tablePair.zones.map(\.id)
        return [.playtest(tempo: nil), .guided(tempo: nil), .pair(first: pads[0], second: pads[1]),
                .phrases(first: pads[0], second: pads[1])]
    }

    func testStoppingBeforeTheFirstFrameLeavesNothing() throws {
        for exercise in exercises {
            var take: SessionRecorder? = try recorder(exercise)
            XCTAssertThrowsError(try take?.finish()) {
                XCTAssertTrue($0.localizedDescription.hasPrefix("No camera picture was captured"))
            }
            take = nil
            XCTAssertEqual(saved, [])
        }
    }

    func testAnAbandonedTakeLeavesNothing() throws {
        for exercise in exercises {
            var take: SessionRecorder? = try recorder(exercise)
            try take?.append(GrayFrame(width: 16, height: 9, pixels: [UInt8](repeating: 9, count: 144), time: 10.1))
            XCTAssertEqual(saved, [])
            take = nil
            XCTAssertEqual(saved, [])
        }
    }

    /// A frame without a usable camera time carries its arrival time, which is later.
    func testFramesOutOfOrderDoNotSpoilTheTake() throws {
        for exercise in exercises {
            let take = try recorder(exercise)
            for (i, time) in [10.10, 10.17, 10.15, 10.20].enumerated() {
                try take.append(GrayFrame(width: 16, height: 9, pixels: [UInt8](repeating: UInt8(i), count: 144), time: time))
            }
            [Float](repeating: 0.001, count: 48000).withUnsafeBufferPointer { take.append(time: 10, pcm: $0) }
            _ = try take.finish()
            let replay = try Replay(url: take.url)
            XCTAssertEqual(replay.session.frameTimes.count, 3)
            XCTAssertEqual(replay.frame(2).pixels[0], 3)
            try FileManager.default.removeItem(at: take.url)
        }
    }

    func testTheMicClockStopsWithTheMic() {
        let audio = DrumAudio()
        audio.configure(.tablePair)
        XCTAssertEqual(audio.heardThrough, -.infinity)
        var left = [Float](repeating: 0, count: 64), right = left
        [Float](repeating: 0, count: 64).withUnsafeBufferPointer { quiet in
            for block in 0..<10 {
                audio.simulate(quiet, at: 5 + Double(block * 64) / 48000, scene: nil, left: &left, right: &right)
            }
        }
        XCTAssertEqual(audio.heardThrough, 5 + 640.0 / 48000, accuracy: 1e-9)
    }

    /// The length of a take comes from a whole number of samples, the plan from seconds.
    func testAFullPairIsCompleteAtEverySampleRate() throws {
        let pads = Setup.tablePair.zones.map(\.id)
        for rate in [8000.0, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 88200, 96000] {
            let url = folder.appending(path: "\(rate).drumsession")
            let take = try SessionRecorder(at: url, setup: .tablePair, rate: rate, start: 10,
                                           exercise: .pair(first: pads[0], second: pads[1]))
            try take.append(GrayFrame(width: 16, height: 9, pixels: [UInt8](repeating: 9, count: 144), time: 10.1))
            let quiet = [Float](repeating: 0.001, count: 512)
            for block in 0..<Int((take.pattern.duration + 1) * rate) / 512 {
                quiet.withUnsafeBufferPointer { take.append(time: 10 + Double(block * 512) / rate, pcm: $0) }
            }
            XCTAssertTrue(take.capturedPairEnd(inputFrames: 512))
            let saved = try take.finish(routesDrained: true)
            XCTAssertEqual(saved.playtest?.pair?.complete, true, "\(rate)")
            XCTAssertEqual(saved.playtest?.score.prompts, take.pattern.prompts.count, "\(rate)")
        }
    }

    func testAFinishedTakeIsPublishedWhole() throws {
        for exercise in exercises {
            let take = try recorder(exercise)
            try take.append(GrayFrame(width: 16, height: 9, pixels: [UInt8](repeating: 9, count: 144), time: 10.1))
            [Float](repeating: 0.001, count: 48000).withUnsafeBufferPointer { take.append(time: 10, pcm: $0) }
            _ = try take.finish()
            XCTAssertEqual(saved, ["Take.drumsession"])
            XCTAssertEqual(try Replay(url: take.url).session.frameTimes.count, 1)
            try FileManager.default.removeItem(at: take.url)
        }
    }
}
