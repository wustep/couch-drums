import XCTest

@testable import CouchDrumsCore

final class SensorIntegrationTests: XCTestCase {
    func testLoopbackPairingAndRemoteChordReachAudioCallback() {
        let code = "045190"
        let setup = Setup.couch
        let mac = DrumAudio()
        mac.configure(setup)
        let bound = expectation(description: "UDP listener bound to localhost")
        let paired = expectation(description: "Client received acknowledgement")
        let received = expectation(description: "UDP chord")
        received.expectedFulfillmentCount = 2
        var port: UInt16?
        var hits = [SensorPacket]()
        let server = SensorLink(
            status: { _ in },
            receive: { packet in
                DispatchQueue.main.async {
                    hits.append(packet)
                    received.fulfill()
                }
            })
        let client = SensorLink(
            status: { status in if status == "Paired" { paired.fulfill() } },
            receive: { _ in XCTFail("reverse hit") })
        defer {
            client.stop()
            server.stop()
        }
        server.host(code: code, loopback: true) { p in
            port = p
            bound.fulfill()
        }
        wait(for: [bound], timeout: 4)
        guard let port else { return }
        client.connect(code: code, localhostPort: port)
        wait(for: [paired], timeout: 4)
        var phoneSetup = setup
        phoneSetup.zones[2].id = "different-setup"
        phoneSetup.zones[2].calibration.curve = 1.1
        let phone = DrumAudio()
        phone.configure(phoneSetup, muted: true)
        var pcm = [Float](repeating: 0, count: 64)
        pcm[8] = 0.61
        var l = pcm
        var r = pcm
        pcm.withUnsafeBufferPointer { phone.simulate($0, at: 0.5, scene: Focus([1, 2]), left: &l, right: &r) }
        XCTAssertTrue((l + r).allSatisfy { $0 == 0 })
        var sent = [Int]()
        while let hit = phone.poll() {
            sent.append(hit.velocity)
            client.transmit(zone: phoneSetup.zones[hit.zone], velocity: hit.velocity)
        }
        XCTAssertEqual(sent.count, 2)
        XCTAssertNotEqual(sent.first, sent.last)
        wait(for: [received], timeout: 4)
        XCTAssertEqual(hits.map(\.sequence), [1, 2])
        for packet in hits { XCTAssertTrue(mac.playRemote(packet, setup: setup, time: 1)) }
        let silence = [Float](repeating: 0, count: 64)
        var left = silence
        var right = silence
        silence.withUnsafeBufferPointer { mac.simulate($0, at: 1, scene: nil, left: &left, right: &right) }
        XCTAssertTrue(left.contains(where: { $0 != 0 }))
        let notes = [mac.poll(), mac.poll()].compactMap { $0 }
        XCTAssertEqual(notes.map(\.zone), [1, 2])
        XCTAssertEqual(notes.map(\.velocity), sent)
        XCTAssertNil(mac.poll())
    }

    func testInvalidCodesAndUnknownMacRoutesFailClosed() {
        XCTAssertFalse(SensorLink.valid("12345a"))
        XCTAssertTrue(SensorLink.valid("000014"))
        let mac = DrumAudio()
        mac.configure(.desk)
        XCTAssertFalse(
            mac.playRemote(
                SensorPacket(.hit, code: "123456", zone: "x", instrument: .leftKick, velocity: 50), setup: .desk,
                time: 1))
    }
}
