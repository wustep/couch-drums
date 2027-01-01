import XCTest
@testable import CouchDrumsCore

final class CameraDeliveryTests: XCTestCase {
    private func check(_ reading: CameraDelivery.Reading, fps: Double, age: Double?, gap: Double,
                       file: StaticString = #filePath, line: UInt = #line) {
        guard case .live(let actual, let mean, let longest) = reading else {
            return XCTFail("Expected measured clocks", file: file, line: line)
        }
        XCTAssertEqual(actual, fps, accuracy: 1e-7, file: file, line: line)
        XCTAssertEqual(longest, gap, accuracy: 1e-8, file: file, line: line)
        if let age {
            XCTAssertEqual(mean ?? -1, age, accuracy: 1e-8, file: file, line: line)
        } else {
            XCTAssertNil(mean, file: file, line: line)
        }
    }

    func testSteadyRatesIncludeHandoffAndTimeBetweenFrames() {
        for fps in [25, 30, 60, 120, 240] {
            var delivery = CameraDelivery()
            for i in 0...fps * 3 {
                let ready = 1_000_000 + Double(i) / Double(fps)
                delivery.record(capture: ready - 0.030 - 0.008, ready: ready)
            }
            let dt = 1 / Double(fps)
            check(delivery.poll(at: 1_000_003), fps: Double(fps), age: 0.038 + dt / 2, gap: dt)
        }
    }

    func testDropStallAndBurstAreCountedByElapsedTime() {
        var delivery = CameraDelivery()
        for i in 0...25 where i != 8 {
            let ready = Double(i) / 25
            delivery.record(capture: ready - 0.038, ready: ready)
        }
        check(delivery.poll(at: 1), fps: 24, age: 0.058 + 0.04 * 0.04, gap: 0.08)
        var burst = CameraDelivery()
        for time in [0, 0.3, 0.301, 0.302, 0.4, 0.4, 0.5] {
            burst.record(capture: time - 0.01, ready: time)
        }
        let area = [0.30, 0.001, 0.001, 0.098, 0.10].map { $0 * $0 / 2 }.reduce(0, +)
        check(burst.poll(at: 0.5), fps: 12, age: 0.01 + area / 0.5, gap: 0.3)
    }

    func testClipBothEndsAndExpireMissingTimestamp() {
        var delivery = CameraDelivery()
        delivery.record(capture: nil, ready: 0)
        for i in 1...9 {
            let t = Double(i) / 4
            delivery.record(capture: t - 0.02, ready: t)
            if i == 8 { check(delivery.poll(at: 2.125), fps: 4, age: nil, gap: 0.25) }
        }
        delivery.record(capture: 2.48, ready: 2.5)
        check(delivery.poll(at: 2.625), fps: 4, age: 0.145, gap: 0.25)
    }

    func testWaitPreemptsThrottleAndRestartsWithoutOldNumbers() {
        var delivery = CameraDelivery()
        XCTAssertEqual(delivery.poll(at: 0), .measuring)
        delivery.record(capture: 0, ready: 0)
        XCTAssertEqual(delivery.poll(at: 0.1), .measuring)
        for i in 1...6 {
            let t = Double(i) / 10
            delivery.record(capture: t, ready: t)
        }
        check(delivery.poll(at: 0.6), fps: 10, age: 0.05, gap: 0.1)
        XCTAssertEqual(delivery.poll(at: 0.751), .waiting)
        delivery.record(capture: 0.8, ready: 0.8)
        check(delivery.poll(at: 0.8), fps: 8.75, age: 0.0625, gap: 0.2)
        delivery.record(capture: 3, ready: 3)
        XCTAssertEqual(delivery.poll(at: 3), .measuring)
        delivery.record(capture: 0.1, ready: 0.1)
        XCTAssertEqual(delivery.poll(at: 0.1), .measuring)
    }

    func testUnusableCameraStampsKeepTrackerFallbackButCannotClaimFreshFrames() {
        for t in [Double.nan, Double.infinity, 8, 20, 10.001, 9.95, 10] {
            let frame = GrayFrame(width: 1, height: 1, pixels: [0], timestamp: t, arrival: 10)
            XCTAssertEqual(frame.time, abs(t - 10) < 2 ? t : 10)
            XCTAssertEqual(frame.hasCaptureTime, t == 9.95 || t == 10)
        }
        for invalid: Double? in [nil, .nan, .infinity, 0.1] {
            var delivery = CameraDelivery()
            delivery.record(capture: invalid, ready: 0)
            delivery.record(capture: 0.5, ready: 0.5)
            check(delivery.poll(at: 0.5), fps: 2, age: nil, gap: 0.5)
        }
    }

    func testBoundedHistoryAndNonfinitePolling() {
        var delivery = CameraDelivery()
        for i in 0...4000 {
            let ready = Double(i) / 1000
            delivery.record(capture: ready, ready: ready)
        }
        delivery.record(capture: nil, ready: .nan)
        let current = delivery.poll(at: 4)
        check(current, fps: 1000, age: 0.0005, gap: 0.001)
        XCTAssertEqual(delivery.poll(at: .infinity), current)
    }
}
