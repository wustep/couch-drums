import CoreMIDI
import Foundation
import Network

public struct SensorPacket: Codable, Equatable {
    public enum Kind: String, Codable { case hello, ready, hit }
    public let version: Int
    public let kind: Kind
    public let code: String
    public let sequence: UInt32
    public let zone: String
    public let instrument: Instrument
    public let velocity: Int
    public init(
        _ kind: Kind, code: String, sequence: UInt32 = 0, zone: String = "",
        instrument: Instrument = .snare, velocity: Int = 0
    ) {
        version = 1
        self.kind = kind
        self.code = code
        self.sequence = sequence
        self.zone = zone
        self.instrument = instrument
        self.velocity = velocity
    }
    public static func accept(_ data: Data, code: String) -> SensorPacket? {
        guard data.count <= 1200, let p = try? JSONDecoder().decode(Self.self, from: data),
            p.version == 1, p.code == code, code.count == 6,
            p.kind != .hit || ((1...127).contains(p.velocity) && !p.zone.isEmpty)
        else { return nil }
        return p
    }
}

/// UDP uses one Bonjour service per Mac. The short code prevents accidental
/// cross-pairing in the same room. It is not encryption. Use on a trusted LAN.
public final class SensorLink {
    public static let service = "_couchdrum._udp"
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var peer: NWConnection?
    private var candidates: [NWConnection] = []
    private var code = ""
    private var sequence: UInt32 = 0, last: UInt32 = 0
    private var pulse: DispatchSourceTimer?
    private var heard = 0.0
    private let queue = DispatchQueue(label: "CouchDrums.sensor", qos: .userInteractive)
    private let status: (String) -> Void
    private let receive: (SensorPacket) -> Void

    public init(status: @escaping (String) -> Void, receive: @escaping (SensorPacket) -> Void) {
        self.status = status
        self.receive = receive
    }
    public func stop() { queue.async { self.reset() } }
    private func reset() {
        pulse?.cancel()
        pulse = nil
        listener?.cancel()
        browser?.cancel()
        listener = nil
        browser = nil
        candidates.forEach { $0.cancel() }
        candidates.removeAll()
        peer = nil
        sequence = 0
        last = 0
    }
    private func send(_ packet: SensorPacket, over connection: NWConnection) {
        guard let bytes = try? JSONEncoder().encode(packet) else { return }
        connection.send(content: bytes, completion: .idempotent)
    }
    public func transmit(zone: Zone, velocity: Int) {
        queue.async {
            guard let peer = self.peer else { return }
            self.sequence &+= 1
            let packet = SensorPacket(
                .hit, code: self.code, sequence: self.sequence, zone: zone.id,
                instrument: zone.instrument, velocity: velocity)
            self.send(packet, over: peer)
        }
    }
    public func host(code: String) {
        queue.async { [self] in
            self.reset()
            self.code = code
            do {
                let listener = try NWListener(using: .udp)
                self.listener = listener
                listener.service = .init(name: "Couch Drums", type: Self.service)
                listener.stateUpdateHandler = { [weak self] state in
                    if case .failed(let err) = state { self?.status(err.localizedDescription) }
                }
                listener.newConnectionHandler = { [weak self] connection in self?.attach(connection) }
                listener.start(queue: self.queue)
                self.watch()
                self.status("Waiting for iPhone")
            } catch { self.status(error.localizedDescription) }
        }
    }
    public func connect(code: String) {
        queue.async { [self] in
            self.reset()
            self.code = code
            let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: .udp)
            self.browser = browser
            browser.stateUpdateHandler = { [weak self] state in
                if case .failed(let err) = state { self?.status(err.localizedDescription) }
            }
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                guard let self else { return }
                for result in results where !self.candidates.contains(where: { $0.endpoint == result.endpoint }) {
                    self.attach(NWConnection(to: result.endpoint, using: .udp))
                }
            }
            self.watch()
            self.status("Looking for Mac")
            browser.start(queue: self.queue)
        }
    }
    private func watch() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        pulse = timer
        timer.schedule(deadline: .now(), repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.peer != nil && ProcessInfo.processInfo.systemUptime - self.heard > 4 {
                self.peer = nil
                self.last = 0
                self.status("Reconnecting")
            }
            if self.browser != nil {
                for c in self.candidates where c.state == .ready {
                    self.send(SensorPacket(.hello, code: self.code), over: c)
                }
            }
        }
        timer.resume()
    }
    private func attach(_ c: NWConnection) {
        guard candidates.count < 16 else {
            c.cancel()
            return
        }
        candidates.append(c)
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c else { return }
            switch state {
            case .ready: self.read(c)
            case .failed, .cancelled: self.candidates.removeAll { $0 === c }
            default: break
            }
        }
        c.start(queue: queue)
    }
    private func read(_ c: NWConnection) {
        c.receiveMessage { [weak self, weak c] data, _, _, err in
            guard let self, let c, self.candidates.contains(where: { $0 === c }) else { return }
            guard err == nil else {
                c.cancel()
                return
            }
            defer { if c.state == .ready { self.read(c) } }
            guard let data, let p = SensorPacket.accept(data, code: self.code),
                self.peer == nil || self.peer === c
            else { return }
            if (p.kind == .hello && self.listener != nil) || (p.kind == .ready && self.browser != nil) {
                if self.peer == nil {
                    self.status("Paired")
                    self.peer = c
                }
                self.heard = ProcessInfo.processInfo.systemUptime
                if p.kind == .hello { self.send(SensorPacket(.ready, code: self.code), over: c) }
            } else if p.kind == .hit && self.listener != nil && self.peer === c && p.sequence > self.last {
                self.last = p.sequence
                self.receive(p)
            }
        }
    }
}

public final class MIDISource {
    private var client: MIDIClientRef = 0
    private var source: MIDIEndpointRef = 0
    public init() throws {
        let name = "Couch Drums" as CFString
        let status = MIDIClientCreateWithBlock(name, &client, nil)
        guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        let result = MIDISourceCreateWithProtocol(client, name, ._1_0, &source)
        guard result == noErr else {
            MIDIClientDispose(client)
            client = 0
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(result))
        }
    }
    deinit {
        if source != 0 { MIDIEndpointDispose(source) }
        if client != 0 { MIDIClientDispose(client) }
    }
    public func send(note: UInt8, velocity: Int) {
        emit(0x99, note, UInt8(clamping: min(127, velocity)))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak self] in self?.emit(0x89, note, 0) }
    }
    private func emit(_ status: UInt32, _ note: UInt8, _ velocity: UInt8) {
        var list = MIDIEventList()
        var word = (UInt32(2) << 28) | (status << 16) | (UInt32(note) << 8) | UInt32(velocity)
        withUnsafeMutablePointer(to: &list) { ptr in
            let first = MIDIEventListInit(ptr, ._1_0)
            _ = MIDIEventListAdd(ptr, MemoryLayout<MIDIEventList>.size, first, 0, 1, &word)
            MIDIReceivedEventList(source, ptr)
        }
    }
}
