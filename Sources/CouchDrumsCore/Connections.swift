import CoreMIDI
import CryptoKit
import Foundation
import Network

/// Bonjour only finds candidate endpoints. An authenticated challenge and
/// confirmation are required before either endpoint enters the paired state.
public final class SensorLink {
    public static let service = "_couchdrum._udp"
    public static func invitation() -> String {
        SymmetricKey(size: .bits128).withUnsafeBytes { bytes in
            bytes.map { String(format: "%02X", $0) }.joined()
        }
    }
    public static func valid(_ code: String) -> Bool {
        code.utf8.count == 32 && code.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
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
    private var session: SensorSession?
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
        session = nil
    }
    private func send(
        _ kind: SensorPacket.Kind, over connection: NWConnection, zone: Zone? = nil, velocity: Int = 0
    ) {
        guard let bytes = session?.seal(kind, zone: zone, velocity: velocity) else { return }
        connection.send(
            content: bytes,
            completion: .contentProcessed { [weak self] err in
                if let err { self?.trace("Send error \(err)") }
            })
    }
    public func transmit(zone: Zone, velocity: Int) {
        queue.async {
            guard self.client, let peer = self.peer else { return }
            self.send(.hit, over: peer, zone: zone, velocity: velocity)
        }
    }
    /// A loopback-only listener avoids publishing anything during XCTest.
    public func host(code: String, loopback: Bool = false, ready: ((UInt16) -> Void)? = nil) {
        queue.async { [self] in
            self.reset()
            guard let link = SensorSession(role: .mac, code: code) else {
                self.status("Invalid pairing key")
                return
            }
            self.session = link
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
            guard let link = SensorSession(role: .phone, code: code) else {
                self.status("Invalid pairing key")
                return
            }
            self.client = true
            self.session = link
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
    private func keepAlive(_ c: NWConnection) {
        if let kind = session?.heartbeat { send(kind, over: c) }
    }
    private func watch() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        pulse = timer
        timer.schedule(deadline: .now(), repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.peer != nil && ProcessInfo.processInfo.systemUptime - self.heard > 4 {
                self.peer = nil
                self.status("Reconnecting")
            }
            if self.client {
                for c in self.candidates where c.state == .ready && (self.peer == nil || self.peer === c) {
                    if !self.resolveLocalService(c) { self.keepAlive(c) }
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
        if !client {
            // A silent UDP sender must not occupy an admission slot indefinitely.
            queue.asyncAfter(deadline: .now() + 5) { [weak self, weak c] in
                guard let self, let c, self.peer !== c else { return }
                c.cancel()
            }
        }
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, self.candidates.contains(where: { $0 === c }) else { return }
            self.trace("Connection \(state)")
            switch state {
            case .ready:
                if self.resolveLocalService(c) { return }
                self.read(c)
                if self.client { self.keepAlive(c) }
            case .failed, .cancelled:
                self.localRedirect.removeValue(forKey: ObjectIdentifier(c))
                self.candidates.removeAll { $0 === c }
                if self.peer === c {
                    self.peer = nil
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
            guard self.peer == nil || self.peer === c else {
                if !self.client { c.cancel() }
                return
            }
            guard let data, let packet = self.session?.open(data) else {
                if !self.client && self.peer !== c { c.cancel() }
                return
            }
            switch packet.kind {
            case .hello: self.send(.challenge, over: c)
            case .challenge: self.send(.confirm, over: c)
            case .confirm, .ready:
                if self.peer == nil {
                    self.peer = c
                    self.status("Paired")
                }
                self.heard = ProcessInfo.processInfo.systemUptime
                if packet.kind == .confirm { self.send(.ready, over: c) }
            case .hit:
                guard !self.client, self.peer === c else { return }
                self.heard = ProcessInfo.processInfo.systemUptime
                self.receive(packet)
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
