import AVFoundation
import XCTest
@testable import CouchDrumsCore

final class PairRecordingTests: XCTestCase {
    private func temporaryTake() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func recorder() throws -> SessionRecorder {
        var setup = Setup.tablePair
        for i in setup.zones.indices { setup.zones[i].name = "Pad" }
        let take = try SessionRecorder(at: temporaryTake(), setup: setup, rate: 1000, start: 100,
                                       exercise: .pair(first: "snare", second: "hiHat"))
        for t in [0.02, 0.037, 0.095] {
            try take.append(GrayFrame(width: 4, height: 4, pixels: Array(0..<16), time: 100 + t),
                            arrival: 100 + t + 0.01)
        }
        return take
    }

    private func event(_ time: Double, _ zone: String, to take: SessionRecorder) {
        take.append(Played(zone: zone == "snare" ? 1 : 0, velocity: 78, input: 100 + time,
                           output: 100 + time + 0.09, inputBlock: 100 + time, accepted: 100 + time,
                           scheduled: 100 + time + 0.03, mic: true, peak: 0.5), zone: zone)
    }

    func testPairKeepsPromptIdentityDistinctFromPlayedNotesAndCropsOnlyTheTail() throws {
        let take = try recorder()
        let plan = take.pattern
        let order = ["snare", "hiHat", "snare", "hiHat", "snare", "snare", "hiHat", "hiHat"]
        XCTAssertEqual(plan.prompts.map(\.zone), order)
        var mic = [Float](repeating: 0, count: 9920)
        for (i, cue) in plan.prompts.enumerated() {
            // A silent fourth window and a wrong first reply. The last
            // scheduled output is late, but the player's input was on cue.
            if i != 3 { mic[Int((cue.time * 1000).rounded())] = 0.5 }
            if i != 3 { event(cue.time + 0.25, i == 0 ? "hiHat" : cue.zone, to: take) }
        }
        for t in [9.899, 9.9, 9.91] { event(t, "snare", to: take) }
        try take.append(GrayFrame(width: 4, height: 4, pixels: Array(0..<16), time: 109.9))
        mic.withUnsafeBufferPointer { take.append(time: 100, pcm: $0, reference: $0, slope: $0) }
        XCTAssertFalse(take.capturedPairEnd(inputFrames: 64))
        mic.prefix(64).withUnsafeBufferPointer { take.append(time: 110, pcm: $0) }
        XCTAssertTrue(take.capturedPairEnd(inputFrames: 64))
        _ = try take.finish(routesDrained: true)
        let replay = try Replay(url: take.url).promptedSection()
        let meta = try XCTUnwrap(replay.session.playtest)
        let pair = try XCTUnwrap(meta.pair)
        XCTAssertTrue(pair.complete)
        XCTAssertEqual(pair.first, "snare")
        XCTAssertEqual(pair.second, "hiHat")
        XCTAssertEqual(pair.restStart, 7.9, accuracy: 1e-8)
        XCTAssertEqual(pair.plannedDuration, 9.9, accuracy: 1e-8)
        XCTAssertEqual(pair.restHits, 1)
        XCTAssertNil(meta.freePlayStart)
        XCTAssertEqual(meta.events.count, 8)
        XCTAssertEqual(meta.score.prompts, 8)
        XCTAssertEqual(meta.score.correct, 6)
        XCTAssertEqual(meta.score.hits, 7)
        XCTAssertEqual(meta.score.extras, 1)
        XCTAssertEqual(replay.session.prompts.map(\.zone), order)
        XCTAssertEqual(replay.session.labels.map(\.zone), Array(order.prefix(3)) + Array(order.suffix(4)))
        XCTAssertEqual(replay.session.output.first?.zone, "hiHat")
        XCTAssertEqual(try XCTUnwrap(replay.session.output.last?.time), 9.989, accuracy: 1e-8)
        XCTAssertEqual(replay.mic, Array(mic.prefix(9900)))
        XCTAssertEqual(replay.speaker, replay.mic)
        XCTAssertEqual(replay.slopes, replay.mic)
        XCTAssertEqual(replay.session.frameTimes.count, 3)
        XCTAssertEqual(replay.session.frameArrivals?.count, 3)
    }

    func testEarlyFinishKeepsOnlyClosedPromptsAndNeverClaimsCleanRest() throws {
        for (count, closed) in [(300, 0), (1675, 0), (1801, 1), (2350, 1), (8500, 8), (9900, 8)] {
            let take = try recorder()
            var mic = [Float](repeating: 0, count: count)
            for cue in take.pattern.prompts where cue.time * 1000 < Double(count) {
                mic[Int(cue.time * 1000)] = 0.4
            }
            mic.withUnsafeBufferPointer { take.append(time: 100, pcm: $0) }
            let session = try take.finish()
            XCTAssertEqual(session.playtest?.pair?.complete, false)
            XCTAssertEqual(session.playtest?.score.prompts, closed)
            XCTAssertEqual(session.labels.count, closed)
            XCTAssertEqual(session.prompts.count, closed)
            XCTAssertEqual(try Replay(url: take.url).mic.count, count)
        }
    }

    func testPreviousGuideImpactIsDiscardedBeforeFinalRouteCheck() {
        for size in [64, 32] {
            let engine = DrumAudio()
            let setup = Setup.tablePair
            XCTAssertTrue(engine.configure(setup))
            engine.captureSurfaces(true)
            var pcm = [Float](repeating: 0, count: 512)
            pcm[65] = 0.5
            var left = [Float](repeating: 0, count: size), right = left
            pcm.withUnsafeBufferPointer { buffer in
                for i in stride(from: 0, to: pcm.count, by: size) {
                    engine.simulate(UnsafeBufferPointer(rebasing: buffer[i..<(i + size)]),
                                    at: 100 + Double(i) / 48000, scene: Focus([0]), left: &left, right: &right)
                }
            }
            engine.captureSurfaces(false)
            XCTAssertFalse(engine.recordingRoutesDrained)
            engine.processSurfaces(setup, now: 101, learning: false) { _, _ in XCTFail() }
            XCTAssertTrue(engine.recordingRoutesDrained)
            XCTAssertNil(engine.poll())
        }
    }

    func testQueueLossAndInternalMicGapMarkAnOtherwiseFullPairPartial() throws {
        for gap in [0, 32] {
            let take = try recorder()
            let mic = [Float](repeating: 0, count: 5000)
            mic.withUnsafeBufferPointer {
                take.append(time: 100, pcm: $0)
                take.append(time: 105 + Double(gap) / 1000, pcm: $0)
                take.append(time: 110.1, pcm: $0)
            }
            let session = try take.finish(missedQueueWrites: gap == 0 ? 1 : 0, routesDrained: true)
            let info = try XCTUnwrap(session.playtest)
            XCTAssertEqual(info.duration, 9.9)
            XCTAssertEqual(info.pair?.complete, false)
            XCTAssertEqual(info.score.prompts, 8)
        }
    }

    func testUnfinishedOrFailedPairNeverPublishesPartialMediaOrReplacesAnotherTake() throws {
        let abandoned = try recorder()
        XCTAssertFalse(FileManager.default.fileExists(atPath: abandoned.url.path))
        XCTAssertThrowsError(try abandoned.finish())
        XCTAssertFalse(FileManager.default.fileExists(atPath: abandoned.url.path))
        let collision = try recorder()
        [Float](repeating: 0, count: 500).withUnsafeBufferPointer { collision.append(time: 100, pcm: $0) }
        let marker = Data("previous take".utf8)
        try marker.write(to: collision.url)
        XCTAssertThrowsError(try collision.finish())
        XCTAssertEqual(try Data(contentsOf: collision.url), marker)
        XCTAssertThrowsError(try SessionRecorder(at: collision.url, setup: .tablePair, rate: 48000, start: 1,
                                                 exercise: .pair(first: "snare", second: "hiHat")))
        XCTAssertEqual(try Data(contentsOf: collision.url), marker)
    }

    func testMissingAndIdenticalPadsNeverOpenRecordingFiles() {
        for second in ["snare", "missing"] {
            let url = temporaryTake()
            XCTAssertThrowsError(try SessionRecorder(at: url, setup: .tablePair, rate: 48000, start: 1,
                                                     exercise: .pair(first: "snare", second: second)))
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        }
    }

    func testGeneratedPairReplaysBothBlockSizesWithAnIntentionalMiss() throws {
        for size in [64, 32] {
            let url = temporaryTake()
            let taps = try Synthetic.recordPair(at: url, quantum: size, skipping: [5])
            let data = try Replay(url: url)
            let play = try XCTUnwrap(data.session.playtest)
            XCTAssertEqual(data.session.quantum, size)
            XCTAssertEqual(play.pair?.complete, true)
            XCTAssertEqual(play.score.correct, 7)
            XCTAssertEqual(play.score.prompts, 8)
            XCTAssertEqual(play.score.extras, 0)
            XCTAssertEqual(data.session.labels.map(\.zone), taps.map(\.zone))
            XCTAssertEqual(play.events.map(\.zone), taps.map(\.zone))
            for quantum in [64, 32] {
                var replay = Evaluation()
                replay.quantum = quantum
                XCTAssertEqual(try replay.run(data).hits.map(\.zone), taps.map(\.zone))
            }
        }
    }

    func testPairReviewMoviePreservesTheTwoSecondRest() async throws {
        let url = temporaryTake()
        _ = try Synthetic.recordPair(at: url, quantum: 64)
        try await ReviewMovie.export(in: url)
        let movie = AVURLAsset(url: url.appending(path: "Review.mov"))
        let audio = try await movie.loadTracks(withMediaType: .audio)
        let video = try await movie.loadTracks(withMediaType: .video)
        let range = try await XCTUnwrap(audio.first).load(.timeRange)
        XCTAssertEqual(range.duration.seconds, 9.9, accuracy: 0.001)
        XCTAssertEqual(video.count, 1)
    }
}
