import Foundation
import Security
import SystemConfiguration

enum RollbackError: LocalizedError {
    case conflict, unverified, pending

    var errorDescription: String? {
        switch self {
        case .conflict: return "Network settings changed elsewhere. NetSwitch left those changes in place."
        case .unverified: return "The previous settings could not be verified. Check Network settings and retry."
        case .pending: return "Resolve the previous network change before applying another profile."
        }
    }
}

struct NetworkSnapshot: Codable, Equatable {
    let serviceID: String
    let ipv4: Data?
    let dns: Data?
    let dnsEnabled: Bool

    init(serviceID: String, ipv4: [String: Any]?, dns: [String: Any]?, dnsEnabled: Bool) throws {
        self.serviceID = serviceID
        self.ipv4 = try ipv4.map { try PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0) }
        self.dns = try dns.map { try PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0) }
        self.dnsEnabled = dnsEnabled
    }

    init(service: SCNetworkService) throws {
        guard let id = SCNetworkServiceGetServiceID(service),
              let ip = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeIPv4),
              let dns = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeDNS) else {
            throw RollbackError.unverified
        }
        try self.init(serviceID: id as String,
                      ipv4: SCNetworkProtocolGetConfiguration(ip) as? [String: Any],
                      dns: SCNetworkProtocolGetConfiguration(dns) as? [String: Any],
                      dnsEnabled: SCNetworkProtocolGetEnabled(dns))
    }

    static func unpack(_ data: Data?) throws -> NSDictionary? {
        guard let data else { return nil }
        guard let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary
        else { throw RollbackError.unverified }
        return values
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        // Property lists can serialize dictionary keys in different orders.
        do {
            return try lhs.serviceID == rhs.serviceID && lhs.dnsEnabled == rhs.dnsEnabled
                && unpack(lhs.ipv4) == unpack(rhs.ipv4) && unpack(lhs.dns) == unpack(rhs.dns)
        } catch { return false }
    }
}

struct PendingChange: Codable {
    let before: NetworkSnapshot
    let after: NetworkSnapshot
    let deadline: Date

    func secondsLeft(at now: Date) -> Int {
        max(0, Int(ceil(deadline.timeIntervalSince(now))))
    }

    func restore(read: () throws -> NetworkSnapshot, write: (NetworkSnapshot) throws -> Void) throws {
        let current = try read()
        guard current == after || current == before else { throw RollbackError.conflict }
        // A previous restore may have committed but failed to activate.
        try write(before)
        guard try read() == before else { throw RollbackError.unverified }
    }
}

/// Used serially by one profile operation. Never persist the authorization handle.
public final class RollbackSession {
    private let file: URL
    var authorization: AuthorizationRef?
    private(set) var pending: PendingChange?

    public init(file: URL) { self.file = file }

    deinit { releaseRights() }

    private func releaseRights() {
        if let authorization { AuthorizationFree(authorization, [.destroyRights]) }
        authorization = nil
    }

    public var needsRecovery: Bool { FileManager.default.fileExists(atPath: file.path) }
    public func secondsLeft(at now: Date = Date()) -> Int { pending?.secondsLeft(at: now) ?? 0 }

    public func start(_ profile: Profile) throws {
        guard !needsRecovery else { throw RollbackError.pending }
        defer { if pending == nil { releaseRights() } }
        try NetworkClient.apply(profile, rollback: self)
    }

    func prepare(before: NetworkSnapshot, after: NetworkSnapshot, now: Date = Date()) throws {
        let change = PendingChange(before: before, after: after, deadline: now.addingTimeInterval(30))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard !needsRecovery else { throw RollbackError.pending }
        try PropertyListEncoder().encode(change).write(to: file, options: .atomic)
        pending = change
    }

    public func finish() throws {
        if needsRecovery { try FileManager.default.removeItem(at: file) }
        pending = nil
        releaseRights()
    }

    func recover(read: () throws -> NetworkSnapshot, write: (NetworkSnapshot) throws -> Void) throws {
        let change = try pending ?? PropertyListDecoder().decode(PendingChange.self, from: Data(contentsOf: file))
        try change.restore(read: read, write: write)
        try finish()
    }

    public func restore() throws {
        let change = try pending ?? PropertyListDecoder().decode(PendingChange.self, from: Data(contentsOf: file))
        pending = change
        defer { releaseRights() }
        let auth = try authorization ?? NetworkClient.authorize()
        authorization = auth
        guard let prefs = SCPreferencesCreateWithAuthorization(nil, "NetSwitch" as CFString, nil, auth),
              SCPreferencesLock(prefs, true) else { throw NetworkClientError.preferencesLockFailed }
        defer { SCPreferencesUnlock(prefs) }
        let id = change.before.serviceID as CFString
        guard let service = SCNetworkServiceCopy(prefs, id),
              let ip = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeIPv4),
              let dns = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeDNS) else {
            throw RollbackError.unverified
        }
        try recover(read: {
            guard let fresh = SCPreferencesCreate(nil, "NetSwitch" as CFString, nil),
                  let saved = SCNetworkServiceCopy(fresh, id) else { throw RollbackError.unverified }
            return try NetworkSnapshot(service: saved)
        }, write: { previous in
            let ipv4Settings = try NetworkSnapshot.unpack(previous.ipv4)
            let dnsSettings = try NetworkSnapshot.unpack(previous.dns)
            guard SCNetworkProtocolSetConfiguration(ip, ipv4Settings as CFDictionary?),
                  SCNetworkProtocolSetConfiguration(dns, dnsSettings as CFDictionary?),
                  SCNetworkProtocolSetEnabled(dns, previous.dnsEnabled) else {
                throw NetworkClientError.preferencesCommitFailed
            }
            try NetworkClient.commitChanges(commit: { SCPreferencesCommitChanges(prefs) },
                                            apply: { SCPreferencesApplyChanges(prefs) })
        })
    }
}
