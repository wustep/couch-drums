import CryptoKit
import Foundation

/// UDP v2. The pairing secret is never serialized. Header fields, sequence
/// numbers and the entire encoded body are authenticated before decoding.
public struct SensorPacket: Codable, Equatable {
    public enum Kind: String, Codable { case hello, challenge, confirm, ready, hit }
    public let kind: Kind
    public let sender: UUID
    public let recipient: UUID?
    public let sequence: UInt64
    public let zone: String
    public let instrument: Instrument
    public let velocity: Int
}

/// One invitation per host start. Keep both high-water marks for the entire
/// lifetime of this object, even when Bonjour swaps endpoints or goes quiet.
/// Only SensorLink's serial queue touches this state in production.
struct SensorSession {
    enum Role { case phone, mac }
    private let role: Role
    private let local = UUID()
    private var remote: UUID?
    private var sent: UInt64 = 0
    private var received: UInt64 = 0
    private let invitation: SymmetricKey
    private struct Keys {
        let outgoing: SymmetricKey
        let incoming: SymmetricKey

        init(role: Role, secret: SymmetricKey, context: String) {
            func key(_ label: String) -> SymmetricKey {
                HKDF<SHA256>.deriveKey(
                    inputKeyMaterial: secret, salt: Data("CouchDrums.UDP.v2".utf8),
                    info: Data("\(context)/\(label)".utf8), outputByteCount: 32)
            }
            let up = key("phone-to-mac")
            let down = key("mac-to-phone")
            outgoing = role == .phone ? up : down
            incoming = role == .phone ? down : up
        }
    }
    private let discovery: Keys
    private var session: Keys?
    private(set) var paired = false
    var heartbeat: SensorPacket.Kind { session == nil ? .hello : .confirm }

    init?(role: Role, code: String) {
        guard SensorLink.valid(code) else { return nil }
        self.role = role
        // The canonical ASCII spelling encodes 128 random bits.
        let secret = SymmetricKey(data: Data(code.utf8))
        invitation = secret
        discovery = Keys(role: role, secret: secret, context: "discovery")
    }

    mutating func seal(_ kind: SensorPacket.Kind, zone: Zone? = nil, velocity: Int = 0) -> Data? {
        guard sent < UInt64.max else { return nil }
        let initial = kind == .hello || kind == .challenge
        guard let keys = initial ? discovery : session else { return nil }
        switch (role, kind) {
        case (.phone, .hello): guard remote == nil else { return nil }
        case (.mac, .challenge): guard remote != nil && !paired else { return nil }
        case (.phone, .confirm): break
        case (.mac, .ready): guard paired else { return nil }
        case (.phone, .hit):
            guard paired, let zone, !zone.id.isEmpty, (1...127).contains(velocity) else { return nil }
        default: return nil
        }
        sent += 1
        let packet = SensorPacket(
            kind: kind, sender: local, recipient: remote, sequence: sent,
            zone: zone?.id ?? "", instrument: zone?.instrument ?? .snare, velocity: velocity)
        guard let body = try? JSONEncoder().encode(packet) else { return nil }
        var data = Data([2, initial ? 0 : 1])
        data.append(body)
        guard data.count <= 1168 else { return nil }
        let tag = HMAC<SHA256>.authenticationCode(for: data, using: keys.outgoing)
        data.append(contentsOf: tag)
        return data
    }

    mutating func open(_ data: Data) -> SensorPacket? {
        guard (35...1200).contains(data.count), data.first == 2 else { return nil }
        let mode = data[data.startIndex + 1]
        let body = data.dropLast(32)
        guard mode <= 1, let keys = mode == 0 ? discovery : session,
            HMAC<SHA256>.isValidAuthenticationCode(data.suffix(32), authenticating: body, using: keys.incoming),
            let p = try? JSONDecoder().decode(SensorPacket.self, from: body.dropFirst(2)),
            p.sequence > received, remote == nil || remote == p.sender,
            p.kind == .hello ? p.recipient == nil : p.recipient == local
        else { return nil }
        switch (role, mode, p.kind) {
        case (.mac, 0, .hello), (.phone, 0, .challenge):
            guard !paired else { return nil }
            if remote == nil {
                remote = p.sender
                let phone = role == .phone ? local : p.sender
                let mac = role == .mac ? local : p.sender
                session = Keys(role: role, secret: invitation, context: "session/\(phone)/\(mac)")
            }
        case (.mac, 1, .confirm), (.phone, 1, .ready):
            paired = true
        case (.mac, 1, .hit):
            guard paired, (1...127).contains(p.velocity), !p.zone.isEmpty else { return nil }
        default: return nil
        }
        received = p.sequence
        return p
    }
}
