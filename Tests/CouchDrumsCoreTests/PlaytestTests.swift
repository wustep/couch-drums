import AVFoundation
import XCTest

@testable import CouchDrumsCore

final class PlaytestTests: XCTestCase {
    func testPromptOrderFollowsGeometryForCustomKits() {
        var kit = Setup.couch
        let plan = GuidedPattern(playtest: kit, quick: false)
        kit.zones.reverse()
        for i in kit.zones.indices {
            kit.zones[i].instrument = .crash1
            kit.zones[i].name = "Pad"
        }
        let check = GuidedPattern(playtest: kit, quick: true)
        XCTAssertEqual(check.prompts.count, 18)
        XCTAssertNil(check.freePlayStart)
        XCTAssertEqual(plan.prompts.count, 54)
        XCTAssertEqual(plan.duration, plan.freePlayStart! + 30)
        XCTAssertEqual(
            stride(from: 0, to: 54, by: 6).map { plan.prompts[$0].zone },
            stride(from: 0, to: 18, by: 2).map { check.prompts[$0].zone })
        XCTAssertEqual(Set(plan.prompts.map(\.zone)), Set(kit.zones.map(\.id)))
    }

    func testCheckNeverCreditsSkippedPromptsOrPicksFavorableDuplicates() {
        let plan = GuidedPattern(playtest: .starter, quick: true)
        let cues = plan.prompts
        let responses = [
            Hit(cues[0].time - 0.1, "other", 80), cues[0], cues[1], cues[3],
            Hit(cues[3].time, "other", 100),
        ]
        let during = PromptScore(pattern: plan, responses: responses, elapsed: cues[1].time)
        XCTAssertEqual(during.prompts, 1)
        XCTAssertEqual(during.hits, 1)
        XCTAssertEqual(during.correct, 0)
        XCTAssertEqual(during.extras, 1)
        let final = PromptScore(pattern: plan, responses: responses, elapsed: plan.duration)
        XCTAssertEqual(final.prompts, 10)
        XCTAssertEqual(final.hits, 3)
        XCTAssertEqual(final.correct, 1)
        XCTAssertEqual(final.extras, 2)
        // Right, missed and wrong cover every prompt. Extras are separate.
        XCTAssertEqual(final.correct + final.missed + final.wrong, final.prompts)
        XCTAssertEqual(during.problems, "1 wrong · 1 extra")
        XCTAssertEqual(final.problems, "7 missed · 2 wrong · 2 extra")
        XCTAssertNil(PromptScore(pattern: plan, responses: cues, elapsed: plan.duration).problems)
    }

    func testPlaytestRoundTripSeparatesPromptsFromFreePlay() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var setup = Setup.desk
        setup.zones = Array(setup.zones.prefix(2))
        let recorder = try SessionRecorder(at: url, setup: setup, rate: 1000, start: 100, playtest: true)
        let free = try XCTUnwrap(recorder.pattern.freePlayStart)
        let first = recorder.pattern.prompts[0]
        var mic = [Float](repeating: 0, count: Int((free + 5) * 1000))
        for t in [first.time, free + 2] {
            mic[Int(t * 1000)] = 0.5
            try recorder.append(GrayFrame(width: 4, height: 4, pixels: Array(0..<16), time: 100 + t))
            recorder.append(
                Played(
                    zone: 1, velocity: 79, input: 100 + t, output: 100 + t + 0.012, inputBlock: 100 + t,
                    accepted: 100 + t, scheduled: 100 + t + 0.005, mic: true, peak: 0.5), zone: setup.zones[1].id)
        }
        mic.withUnsafeBufferPointer { recorder.append(time: 100, pcm: $0) }
        _ = try recorder.finish(missedQueueWrites: 3)
        let replay = try Replay(url: url)
        let meta = try XCTUnwrap(replay.session.playtest)
        XCTAssertEqual(meta.freePlayStart, free)
        XCTAssertEqual(meta.missedQueueWrites, 3)
        XCTAssertEqual(meta.score.prompts, 12)
        XCTAssertEqual(meta.score.hits, 1)
        XCTAssertEqual(meta.score.correct, 0)
        XCTAssertEqual(meta.score.extras, 0)
        XCTAssertEqual(meta.events.count, 2)
        XCTAssertEqual(meta.events[0].input, first.time, accuracy: 1e-6)
        XCTAssertEqual(meta.events[0].output, first.time + 0.012, accuracy: 1e-6)
        XCTAssertEqual(replay.session.labels.map(\.zone), [first.zone])
        XCTAssertEqual(replay.mic, mic)
        XCTAssertEqual(replay.session.output.count, 2)
        let prompted = replay.promptedSection()
        XCTAssertEqual(prompted.session.frameTimes.count, 1)
        XCTAssertEqual(prompted.session.output.count, 1)
        XCTAssertEqual(prompted.frames.count, 16)
        XCTAssertEqual(prompted.mic.count, Int((free * 1000).rounded()))
        XCTAssertEqual(prompted.speaker.count, prompted.mic.count)
    }

    func testReviewMovieHasSynchronizedAudioAndVariableRateVideo() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var session = Session(setup: .desk, rate: 48000)
        session.width = 161
        session.height = 91
        session.frameTimes = [0.02, 0.055, 0.065, 0.19, 0.28, 0.46]
        let frames = Data(repeating: 78, count: 161 * 91 * session.frameTimes.count)
        let replay = try Replay(session: session, frames: frames, mic: Array(repeating: 0.03, count: 24000))
        try replay.save(at: url)
        try await ReviewMovie.export(in: url)
        let movie = AVURLAsset(url: url.appending(path: "Review.mov"))
        let video = try await movie.loadTracks(withMediaType: .video)
        let sound = try await movie.loadTracks(withMediaType: .audio)
        XCTAssertEqual(video.count, 1)
        XCTAssertEqual(sound.count, 1)
        let audioTime = try await XCTUnwrap(sound.first).load(.timeRange)
        XCTAssertEqual(audioTime.duration.seconds, 0.5, accuracy: 0.001)
        // A QuickTime track may start at zero with an empty edit before
        // the first exposure. Check the actual sample presentation times.
        let reader = try AVAssetReader(asset: movie)
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(video.first), outputSettings: nil)
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var times = [Double]()
        while let sample = output.copyNextSampleBuffer() {
            if sample.numSamples > 0 { times.append(sample.presentationTimeStamp.seconds) }
        }
        XCTAssertEqual(times.count, session.frameTimes.count + 1)
        for (actual, expected) in zip(times.sorted(), [0] + session.frameTimes) {
            XCTAssertEqual(actual, expected, accuracy: 0.003)
        }
        XCTAssertEqual(try Replay(url: url).frames, frames)
    }
}
