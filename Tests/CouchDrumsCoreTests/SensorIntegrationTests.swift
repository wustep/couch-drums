import Network
import XCTest

@testable import CouchDrumsCore

final class SensorIntegrationTests: XCTestCase {
    func testLoopbackPairingAndRemoteChordReachAudioCallback() throws {
        let code = SensorLink.invitation()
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
        XCTAssertEqual(hits.count, 2)
        XCTAssertLessThan(try XCTUnwrap(hits.first?.sequence), try XCTUnwrap(hits.last?.sequence))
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
        XCTAssertFalse(SensorLink.valid("000014"))
        XCTAssertTrue(SensorLink.valid(SensorLink.invitation()))
        let mac = DrumAudio()
        mac.configure(.desk)
        XCTAssertFalse(
            mac.playRemote(
                SensorPacket(
                    kind: .hit, sender: UUID(), recipient: UUID(), sequence: 1, zone: "x", instrument: .leftKick,
                    velocity: 50), setup: .desk,
                time: 1))
    }
    func testMutualAuthenticationAndSequenceSpace() throws {
        let code = SensorLink.invitation()
        var phone = try XCTUnwrap(SensorSession(role: .phone, code: code))
        var mac = try XCTUnwrap(SensorSession(role: .mac, code: code))
        var unrelated = try XCTUnwrap(SensorSession(role: .mac, code: SensorLink.invitation()))
        let pad = Setup.desk.zones[1]
        let hello = try XCTUnwrap(phone.seal(.hello))
        XCTAssertNil(hello.range(of: Data(code.utf8)))
        XCTAssertNil(unrelated.open(hello))
        XCTAssertNil(phone.open(hello))
        XCTAssertNil(mac.open(Data(hello.dropLast())))
        XCTAssertNil(mac.open(Data(repeating: 0, count: 1201)))
        XCTAssertNil(mac.open(Data(#"{"version":1,"kind":"hello","code":"123456"}"#.utf8)))
        XCTAssertEqual(mac.open(hello)?.kind, .hello)
        XCTAssertNil(mac.open(hello))
        XCTAssertFalse(mac.paired)
        let challenge = try XCTUnwrap(mac.seal(.challenge))
        XCTAssertEqual(phone.open(challenge)?.kind, .challenge)
        XCTAssertFalse(phone.paired)
        XCTAssertNil(phone.seal(.hit, zone: pad, velocity: 66))
        let confirm = try XCTUnwrap(phone.seal(.confirm))
        XCTAssertEqual(mac.open(confirm)?.kind, .confirm)
        XCTAssertNil(mac.open(confirm))
        let ready = try XCTUnwrap(mac.seal(.ready))
        XCTAssertEqual(phone.open(ready)?.kind, .ready)
        XCTAssertNil(phone.open(ready))
        XCTAssertTrue(mac.paired && phone.paired)
        XCTAssertNil(phone.seal(.hit, zone: pad, velocity: 128))
        XCTAssertNil(mac.seal(.hit, zone: pad, velocity: 120))

        let older = try XCTUnwrap(phone.seal(.hit, zone: pad, velocity: 31))
        let hit = try XCTUnwrap(phone.seal(.hit, zone: pad, velocity: 120))
        for index in hit.indices {
            var changed = hit
            changed[index] ^= 1
            XCTAssertNil(mac.open(changed))
        }
        XCTAssertEqual(mac.open(hit)?.velocity, 120)
        XCTAssertNil(mac.open(hit))
        XCTAssertNil(mac.open(older))
        XCTAssertNil(mac.open(hello))
        let late = try XCTUnwrap(phone.seal(.hit, zone: pad, velocity: 42))
        XCTAssertEqual(mac.open(try XCTUnwrap(phone.seal(.confirm)))?.kind, .confirm)
        XCTAssertNil(mac.open(late))

        // Even with a repeated invitation, the new Mac's challenge is fresh.
        var restarted = try XCTUnwrap(SensorSession(role: .mac, code: code))
        XCTAssertEqual(restarted.open(hello)?.kind, .hello)
        XCTAssertNil(restarted.open(confirm))
        XCTAssertNil(restarted.open(hit))
        XCTAssertFalse(restarted.paired)
        var second = try XCTUnwrap(SensorSession(role: .phone, code: code))
        XCTAssertNil(second.open(challenge))
        XCTAssertNil(second.open(ready))
    }

    func testLoopbackRefusesSpoofTamperAndReplayOnPairedEndpoint() throws {
        let bound = expectation(description: "Mac ready")
        let paired = expectation(description: "Verified client")
        let notes = expectation(description: "Only two fresh notes")
        notes.expectedFulfillmentCount = 2
        notes.assertForOverFulfill = true
        let setup = Setup.desk
        let mac = DrumAudio()
        mac.configure(setup)
        let code = SensorLink.invitation()
        var port: UInt16 = 0
        var velocities = [Int]()
        let host = SensorLink(status: { if $0 == "Paired" { paired.fulfill() } }) { packet in
            DispatchQueue.main.async {
                velocities.append(packet.velocity)
                XCTAssertTrue(mac.playRemote(packet, setup: setup, time: 1))
                notes.fulfill()
            }
        }
        defer { host.stop() }
        host.host(code: code, loopback: true) {
            port = $0
            bound.fulfill()
        }
        wait(for: [bound], timeout: 4)
        let endpoint = try XCTUnwrap(NWEndpoint.Port(rawValue: port))
        let sender = NWConnection(host: "127.0.0.1", port: endpoint, using: .udp)
        let stranger = NWConnection(host: "127.0.0.1", port: endpoint, using: .udp)
        defer {
            sender.cancel()
            stranger.cancel()
        }
        let queue = DispatchQueue(label: "sensor.test")
        sender.start(queue: queue)
        stranger.start(queue: queue)
        func send(_ bytes: Data, from socket: NWConnection) {
            socket.send(content: bytes, completion: .contentProcessed { error in XCTAssertNil(error) })
        }
        func reply() throws -> Data {
            let done = expectation(description: "Authenticated reply")
            var bytes: Data?
            sender.receiveMessage { data, _, _, error in
                XCTAssertNil(error)
                bytes = data
                done.fulfill()
            }
            wait(for: [done], timeout: 3)
            return try XCTUnwrap(bytes)
        }
        var phone = try XCTUnwrap(SensorSession(role: .phone, code: code))
        var wrong = try XCTUnwrap(SensorSession(role: .phone, code: SensorLink.invitation()))
        send(try XCTUnwrap(wrong.seal(.hello)), from: stranger)
        send(try XCTUnwrap(phone.seal(.hello)), from: sender)
        XCTAssertEqual(phone.open(try reply())?.kind, .challenge)
        send(try XCTUnwrap(phone.seal(.confirm)), from: sender)
        XCTAssertEqual(phone.open(try reply())?.kind, .ready)
        wait(for: [paired], timeout: 3)

        let first = try XCTUnwrap(phone.seal(.hit, zone: setup.zones[1], velocity: 72))
        let last = try XCTUnwrap(phone.seal(.hit, zone: setup.zones[1], velocity: 113))
        var tampered = last
        tampered[tampered.count - 1] ^= 1
        send(Data(first.dropLast(32)), from: sender)
        send(first, from: sender)
        send(first, from: sender)
        send(tampered, from: sender)
        send(last, from: stranger)
        send(last, from: sender)
        send(last, from: sender)
        // A heartbeat response fences the preceding localhost datagrams.
        send(try XCTUnwrap(phone.seal(.confirm)), from: sender)
        XCTAssertEqual(phone.open(try reply())?.kind, .ready)
        wait(for: [notes], timeout: 3)
        XCTAssertEqual(velocities, [72, 113])
        let silence = [Float](repeating: 0, count: 64)
        var left = silence
        var right = silence
        silence.withUnsafeBufferPointer { mac.simulate($0, at: 1, scene: nil, left: &left, right: &right) }
        XCTAssertEqual(mac.poll()?.velocity, 72)
        XCTAssertEqual(mac.poll()?.velocity, 113)
        XCTAssertNil(mac.poll())
        XCTAssertTrue(left.contains { $0 != 0 })
    }
}
