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
            p.version == 1, p.code == code, SensorLink.valid(code),
            p.kind != .hit || ((1...127).contains(p.velocity) && !p.zone.isEmpty)
        else { return nil }
        return p
    }
}

/// UDP uses one Bonjour service per Mac. The short code prevents accidental
/// cross-pairing in the same room. It is not encryption. Use on a trusted LAN.
public final class SensorLink {
    public static let service = "_couchdrum._udp"
    public static func valid(_ code: String) -> Bool {
        code.utf8.count == 6 && code.utf8.allSatisfy { (48...57).contains($0) }
    }
    // Unique for this process. Bonjour can resolve a same-process service
    // to the scoped Wi-Fi address even though its socket is on localhost.
    // Never rewrite a connection to a different device.
    private static let instance = "Couch Drums " + String(UUID().uuidString.prefix(8))
    private var client = false
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var peer: NWConnection?
    // A scoped Bonjour endpoint can resolve to this same Mac. In that
    // case the unicast route is local even when the service is on Wi-Fi.
    private var localRedirect: [ObjectIdentifier: NWEndpoint] = [:]
    private func serviceEndpoint(_ c: NWConnection) -> NWEndpoint {
        localRedirect[ObjectIdentifier(c)] ?? c.endpoint
    }
    private var candidates: [NWConnection] = []
    private var code = ""
    private var sequence: UInt32 = 0, last: UInt32 = 0
    private var pulse: DispatchSourceTimer?
    private var heard = 0.0
    private let queue = DispatchQueue(label: "CouchDrums.sensor", qos: .userInteractive)
    private let trace: (String) -> Void
    private let status: (String) -> Void
    private let receive: (SensorPacket) -> Void

    public init(
        trace: @escaping (String) -> Void = { _ in }, status: @escaping (String) -> Void,
        receive: @escaping (SensorPacket) -> Void
    ) {
        self.trace = trace
        self.status = status
        self.receive = receive
    }
    public func stop() { queue.async { self.reset() } }
    private func reset() {
        client = false
        pulse?.cancel()
        pulse = nil
        listener?.cancel()
        browser?.cancel()
        listener = nil
        browser = nil
        candidates.forEach { $0.cancel() }
        candidates.removeAll()
        localRedirect.removeAll()
        peer = nil
        sequence = 0
        last = 0
    }
    private func send(_ packet: SensorPacket, over connection: NWConnection) {
        guard let bytes = try? JSONEncoder().encode(packet) else { return }
        connection.send(
            content: bytes,
            completion: .contentProcessed { [weak self] err in
                if let err { self?.trace("Send error \(err)") }
            })
    }
    public func transmit(zone: Zone, velocity: Int) {
        queue.async {
            guard self.client, let peer = self.peer else { return }
            self.sequence &+= 1
            let packet = SensorPacket(
                .hit, code: self.code, sequence: self.sequence, zone: zone.id,
                instrument: zone.instrument, velocity: velocity)
            self.send(packet, over: peer)
        }
    }
    /// A loopback-only listener avoids publishing anything during XCTest.
    public func host(code: String, loopback: Bool = false, ready: ((UInt16) -> Void)? = nil) {
        queue.async { [self] in
            self.reset()
            guard Self.valid(code) else {
                self.status("Enter six digits")
                return
            }
            self.code = code
            do {
                let params = NWParameters.udp
                if loopback { params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any) }
                let listener = try NWListener(using: params)
                self.listener = listener
                if !loopback { listener.service = .init(name: Self.instance, type: Self.service) }
                listener.serviceRegistrationUpdateHandler = { [weak self] change in
                    self?.trace("Registration \(change)")
                }
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self, let listener, self.listener === listener else { return }
                    self.trace("Listener \(state)")
                    switch state {
                    case .ready:
                        if let port = listener.port {
                            ready?(port.rawValue)
                        }
                    case .failed(let err), .waiting(let err): self.status(err.localizedDescription)
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self, weak listener] connection in
                    guard let self, let listener, self.listener === listener else {
                        connection.cancel()
                        return
                    }
                    self.attach(connection)
                }
                listener.start(queue: self.queue)
                self.watch()
                self.status("Waiting for iPhone")
            } catch { self.status(error.localizedDescription) }
        }
    }
    public func connect(code: String, localhostPort: UInt16? = nil) {
        queue.async { [self] in
            self.reset()
            guard Self.valid(code) else {
                self.status("Enter six digits")
                return
            }
            self.client = true
            self.code = code
            self.watch()
            self.status("Looking for Mac")
            if let localhostPort, let port = NWEndpoint.Port(rawValue: localhostPort) {
                self.attach(NWConnection(host: "127.0.0.1", port: port, using: .udp))
                return
            }
            let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: .udp)
            self.browser = browser
            browser.stateUpdateHandler = { [weak self, weak browser] state in
                guard let self, let browser, self.browser === browser else { return }
                self.trace("Browser \(state)")
                switch state {
                case .failed(let err), .waiting(let err): self.status(err.localizedDescription)
                default: break
                }
            }
            browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
                guard let self, let browser, self.browser === browser else { return }
                self.trace("Services \(results.count)")
                for c in self.candidates
                where !results.contains(where: { $0.endpoint == self.serviceEndpoint(c) }) {
                    c.cancel()
                }
                for result in results
                where !self.candidates.contains(where: { self.serviceEndpoint($0) == result.endpoint }) {
                    self.attach(NWConnection(to: result.endpoint, using: .udp))
                }
            }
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
            if self.client {
                for c in self.candidates where c.state == .ready && (self.peer == nil || self.peer === c) {
                    if !self.resolveLocalService(c) { self.send(SensorPacket(.hello, code: self.code), over: c) }
                }
            }
        }
        timer.resume()
    }
    private func resolveLocalService(_ c: NWConnection) -> Bool {
        guard client, case .service(let name, _, _, _) = c.endpoint,
            name == Self.instance, case .hostPort(_, let port) = c.currentPath?.remoteEndpoint
        else { return false }
        trace("Same-process service · using discovered port on loopback")
        let next = NWConnection(host: "127.0.0.1", port: port, using: .udp)
        localRedirect[ObjectIdentifier(next)] = c.endpoint
        c.cancel()
        attach(next)
        return true
    }
    private func attach(_ c: NWConnection) {
        guard candidates.count < 16 else {
            c.cancel()
            return
        }
        candidates.append(c)
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, self.candidates.contains(where: { $0 === c }) else { return }
            self.trace("Connection \(state)")
            switch state {
            case .ready:
                if self.resolveLocalService(c) { return }
                self.read(c)
                if self.client { self.send(SensorPacket(.hello, code: self.code), over: c) }
            case .failed, .cancelled:
                self.localRedirect.removeValue(forKey: ObjectIdentifier(c))
                self.candidates.removeAll { $0 === c }
                if self.peer === c {
                    self.peer = nil
                    self.last = 0
                    self.status("Reconnecting")
                }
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
            if (p.kind == .hello && self.listener != nil) || (p.kind == .ready && self.client) {
                if self.peer == nil {
                    self.peer = c
                    self.status("Paired")
                }
                self.heard = ProcessInfo.processInfo.systemUptime
                if p.kind == .hello { self.send(SensorPacket(.ready, code: self.code), over: c) }
            } else if p.kind == .hit && self.listener != nil && self.peer === c && p.sequence > self.last {
                self.heard = ProcessInfo.processInfo.systemUptime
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

extension DrumAudio {
    /// Enqueue on the same serial control thread as pad taps. IDs survive
    /// setup transfer. Different setups can still share instrument names.
    @discardableResult public func playRemote(_ packet: SensorPacket, setup: Setup, time: Double) -> Bool {
        guard packet.kind == .hit, (1...127).contains(packet.velocity),
            let i = setup.zones.firstIndex(where: { $0.id == packet.zone })
                ?? setup.zones.firstIndex(where: { $0.instrument == packet.instrument })
        else { return false }
        return play(i, velocity: packet.velocity, time: time)
    }
}
