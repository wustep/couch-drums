import DrumDSP
import XCTest

final class BeatClockTests: XCTestCase {
    @discardableResult
    private func render(_ dsp: OpaquePointer, _ frames: Int, at time: Double) -> [Float] {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        cd_output(dsp, &left, &right, Int32(frames), time)
        return left
    }

    func testOriginTracksFirstSampleOfEachAccentedClick() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        for rate in [44_100, 47_999.75, 48_000] {
            cd_prepare(dsp, 48_000, rate)
            cd_controls(dsp, 1, 0.016, 137, 1)
            XCTAssertTrue(cd_beatOrigin(dsp, 137).isNaN)
            var start = 0
            for bar in 0..<4 {
                let frame = Int(ceil(Double(bar) * 240 * rate / 137))
                let offset = bar == 0 ? 0 : 31
                let block = frame - offset
                if block > start {
                    let prior = cd_beatOrigin(dsp, 137)
                    render(dsp, block - start, at: 17 + Double(start) / rate)
                    XCTAssertEqual(cd_beatOrigin(dsp, 137), prior)
                }
                let time = 17 + Double(frame) / rate
                let click = render(dsp, offset + 2, at: 17 + Double(block) / rate)
                XCTAssertEqual(cd_beatOrigin(dsp, 137), time, accuracy: 1e-10)
                XCTAssertEqual(click[offset], 0)
                XCTAssertGreaterThan(click[offset + 1], 0) // The click oscillator starts at zero.
                start = frame + 2
            }
        }
    }

    func testSilentClockKeepsPhaseThroughFourthBeatTempoChange() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        cd_controls(dsp, 1, 0.016, 120, 0)
        let silent = render(dsp, 84_000, at: 10) // Three and a half beats at 48 kHz.
        XCTAssertTrue(silent.allSatisfy { $0 == 0 })
        XCTAssertEqual(cd_beatOrigin(dsp, 120), 10)
        cd_controls(dsp, 1, 0.016, 60, 0)
        XCTAssertTrue(cd_beatOrigin(dsp, 120).isNaN)
        XCTAssertTrue(cd_beatOrigin(dsp, 60).isNaN)
        render(dsp, 24_000, at: 11.75)
        XCTAssertEqual(cd_beatOrigin(dsp, 60), 11.75 - 3.5, accuracy: 1e-10)
        cd_controls(dsp, 1, 0.016, 60, 1)
        XCTAssertEqual(cd_beatOrigin(dsp, 60), 8.25)
        XCTAssertGreaterThan(render(dsp, 2, at: 12.25)[1], 0)
        XCTAssertEqual(cd_beatOrigin(dsp, 60), 12.25)
    }

    func testStopRestartAndRoutePreparationInvalidateOrigin() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        cd_controls(dsp, 1, 0.016, 100, 0)
        render(dsp, 32, at: 0)
        XCTAssertEqual(cd_beatOrigin(dsp, 100), 0)
        cd_controls(dsp, 1, 0.016, 0, 0)
        XCTAssertTrue(cd_beatOrigin(dsp, 100).isNaN)
        XCTAssertTrue(cd_beatOrigin(dsp, 0).isNaN)
        render(dsp, 32, at: 1)
        cd_controls(dsp, 1, 0.016, 100, 0)
        XCTAssertTrue(cd_beatOrigin(dsp, 100).isNaN)
        render(dsp, 32, at: 2)
        XCTAssertEqual(cd_beatOrigin(dsp, 100), 2)
        cd_prepare(dsp, 48_000, 44_100)
        XCTAssertTrue(cd_beatOrigin(dsp, 100).isNaN)
        render(dsp, 32, at: 3)
        XCTAssertEqual(cd_beatOrigin(dsp, 100), 3)
    }

    func testOnlyContinuousCountInPublishesThePlayersDownbeat() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        cd_controls(dsp, 1, 0.016, 240, 0)
        for continuous in [true, false] {
            let time = continuous ? 5.0 : 7.0
            cd_countIn(dsp, 4, continuous)
            XCTAssertTrue(cd_beatOrigin(dsp, 240).isNaN)
            render(dsp, 48_000, at: time)
            XCTAssertEqual(cd_beatOrigin(dsp, 240), time)
            XCTAssertEqual(cd_remaining(dsp), 1)
            render(dsp, 1, at: time + 1)
            XCTAssertEqual(cd_remaining(dsp), 0)
            if continuous {
                XCTAssertEqual(cd_beatOrigin(dsp, 240), time + 1)
            } else {
                XCTAssertTrue(cd_beatOrigin(dsp, 240).isNaN)
                cd_controls(dsp, 1, 0.016, 120, 1)
                render(dsp, 64, at: time + 1.1)
                XCTAssertTrue(cd_beatOrigin(dsp, 120).isNaN)
            }
        }
    }
}
