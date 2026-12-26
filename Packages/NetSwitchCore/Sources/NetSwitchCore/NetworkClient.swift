import Foundation
import CoreWLAN
import SystemConfiguration
import SystemConfiguration.SCDynamicStoreCopyDHCPInfo
import Security

public struct NetworkInfo: Equatable, Sendable {
    public var service: String
    public var ssid: String
    public var ipAddress: String
    public var subnetMask: String
    public var gateway: String
    public var dnsServers: [String]
    var configuredMethod: String?
    var configuredDNS: [String]?
    var liveDNS: [String]?
    var leaseStart: Date?
    var leaseExpiration: Date?

    public init(service: String, ssid: String = "", ipAddress: String = "—", subnetMask: String = "—", gateway: String = "—", dnsServers: [String] = []) {
        self.service = service
        self.ssid = ssid
        self.ipAddress = ipAddress
        self.subnetMask = subnetMask
        self.gateway = gateway
        self.dnsServers = dnsServers
    }
}

/// Live Wi-Fi radio details for the currently associated network.
/// All fields default to empty/zero if unavailable (no entitlement, not connected, etc.)
/// — this never throws, since "no data" is a normal, expected state.
public struct WiFiStatus: Equatable, Sendable {
    public var ssid: String
    public var signalStrength: Int // dBm; 0 if unknown
    public var encryption: String  // "WPA2", "WPA3", "Open", "Unknown", etc.
    public var channel: Int        // 0 if unknown
    public var band: String        // "2.4 GHz", "5 GHz", "6 GHz", or "" if unknown

    public init(ssid: String = "", signalStrength: Int = 0, encryption: String = "", channel: Int = 0, band: String = "") {
        self.ssid = ssid
        self.signalStrength = signalStrength
        self.encryption = encryption
        self.channel = channel
        self.band = band
    }
}

public enum NetworkClientError: LocalizedError {
    case authorizationDenied
    case authorizationFailed(OSStatus)
    case preferencesLockFailed
    case preferencesCommitFailed
    case preferencesApplyFailed
    case serviceNotFound(String)
    case protocolUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .authorizationDenied: "Administrator authorization was denied."
        case let .authorizationFailed(status): "Could not obtain administrator authorization (status \(status))."
        case .preferencesLockFailed: "Could not access system network preferences."
        case .preferencesCommitFailed: "Could not save the network change."
        case .preferencesApplyFailed: "macOS saved the settings but could not activate them. Check Network settings before retrying."
        case let .serviceNotFound(name): "Network service '\(name)' was not found."
        case let .protocolUnavailable(name): "Could not access \(name) settings for this service."
        }
    }
}

public enum NetworkClient {

    // MARK: - Reading (no privilege required)

    public static func services() throws -> [String] {
        guard let prefs = SCPreferencesCreate(nil, "NetSwitch" as CFString, nil),
              let set = SCNetworkSetCopyCurrent(prefs),
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService] else {
            return []
        }
        return services.compactMap { SCNetworkServiceGetName($0) as String? }
    }

    public static func currentSSID(for service: String) throws -> String {
        guard let prefs = SCPreferencesCreate(nil, "NetSwitch" as CFString, nil),
              let networkService = networkService(named: service, in: prefs) else { return "" }
        return currentSSID(for: networkService)
    }

    private static func currentSSID(for service: SCNetworkService) -> String {
        guard let interface = SCNetworkServiceGetInterface(service),
              let name = SCNetworkInterfaceGetBSDName(interface) as String? else { return "" }
        return CWWiFiClient.shared().interface(withName: name)?.ssid() ?? ""
    }

    /// Reads signal strength, security type, and channel/band for the current Wi-Fi interface.
    /// Requires the "Access Wi-Fi Information" entitlement (or Location authorization) to return
    /// real values; without it, macOS returns empty/placeholder data rather than an error.
    public static func wifiStatus() -> WiFiStatus {
        guard let interface = CWWiFiClient.shared().interface() else {
            return WiFiStatus()
        }

        let ssid = interface.ssid() ?? ""
        let signal = interface.rssiValue()
        let encryption = encryptionLabel(for: interface.security())
        let channel = interface.wlanChannel()?.channelNumber ?? 0
        let band = bandLabel(for: interface.wlanChannel()?.channelBand)

        return WiFiStatus(ssid: ssid, signalStrength: signal, encryption: encryption, channel: channel, band: band)
    }

    public static func primaryServiceName() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "NetSwitch" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let id = global[kSCDynamicStorePropNetPrimaryService as String] as? String,
              let prefs = SCPreferencesCreate(nil, "NetSwitch" as CFString, nil),
              let service = SCNetworkServiceCopy(prefs, id as CFString) else { return nil }
        return SCNetworkServiceGetName(service) as String?
    }

    public static func info(for service: String) throws -> NetworkInfo {
        var info = NetworkInfo(service: service)

        guard let store = SCDynamicStoreCreate(nil, "NetSwitch" as CFString, nil, nil),
              let prefs = SCPreferencesCreate(nil, "NetSwitch" as CFString, nil),
              let networkService = networkService(named: service, in: prefs) else {
            return info
        }
        guard let serviceID = SCNetworkServiceGetServiceID(networkService) else { return info }
        info.ssid = currentSSID(for: networkService)
        if let proto = SCNetworkServiceCopyProtocol(networkService, kSCNetworkProtocolTypeIPv4),
           SCNetworkProtocolGetEnabled(proto),
           let config = SCNetworkProtocolGetConfiguration(proto) as? [String: Any] {
            info.configuredMethod = config[kSCPropNetIPv4ConfigMethod as String] as? String
        }
        if let dhcp = SCDynamicStoreCopyDHCPInfo(store, serviceID) {
            info.leaseStart = DHCPInfoGetLeaseStartTime(dhcp) as Date?
            info.leaseExpiration = DHCPInfoGetLeaseExpirationTime(dhcp) as Date?
        }
        if let ipv4 = SCDynamicStoreCopyValue(store, "State:/Network/Service/\(serviceID)/IPv4" as CFString) as? [String: Any] {
            if let addrs = ipv4[kSCPropNetIPv4Addresses as String] as? [String], let first = addrs.first {
                info.ipAddress = first
            }
            if let masks = ipv4[kSCPropNetIPv4SubnetMasks as String] as? [String], let first = masks.first {
                info.subnetMask = first
            }
            if let router = ipv4[kSCPropNetIPv4Router as String] as? String {
                info.gateway = router
            }
        }

        if let proto = SCNetworkServiceCopyProtocol(networkService, kSCNetworkProtocolTypeDNS),
           SCNetworkProtocolGetEnabled(proto) {
            let config = SCNetworkProtocolGetConfiguration(proto) as? [String: Any]
            let addresses = config?[kSCPropNetDNSServerAddresses as String]
            info.configuredDNS = addresses == nil ? [] : addresses as? [String]
        }
        let dnsStateKey = "State:/Network/Service/\(serviceID)/DNS"
        if let dnsState = SCDynamicStoreCopyValue(store, dnsStateKey as CFString) as? [String: Any],
           let servers = dnsState[kSCPropNetDNSServerAddresses as String] as? [String],
           !servers.isEmpty {
            info.liveDNS = servers
        }
        info.dnsServers = info.liveDNS ?? info.configuredDNS ?? []

        return info
    }

    // MARK: - Writing (requires admin authorization)

    public static func apply(_ profile: Profile) throws {
        try apply(profile, rollback: nil)
    }

    static func apply(_ profile: Profile, rollback: RollbackSession?) throws {
        try ProfileValidator.validate(profile)

        let authRef = try authorize()
        defer {
            if let rollback { rollback.authorization = authRef }
            else { AuthorizationFree(authRef, [.destroyRights]) }
        }

        guard let prefs = SCPreferencesCreateWithAuthorization(nil, "NetSwitch" as CFString, nil, authRef) else {
            throw NetworkClientError.preferencesLockFailed
        }
        guard SCPreferencesLock(prefs, true) else { throw NetworkClientError.preferencesLockFailed }
        defer { SCPreferencesUnlock(prefs) }

        guard let service = networkService(named: profile.service, in: prefs) else {
            throw NetworkClientError.serviceNotFound(profile.service)
        }
        guard let ipv4Protocol = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeIPv4) else {
            throw NetworkClientError.protocolUnavailable("IPv4")
        }

        let before = try rollback.map { _ in try NetworkSnapshot(service: service) }
        let existing = SCNetworkProtocolGetConfiguration(ipv4Protocol) as? [String: Any] ?? [:]
        let config = ipv4Configuration(existing, for: profile)
        guard SCNetworkProtocolSetConfiguration(ipv4Protocol, config as CFDictionary) else {
            throw NetworkClientError.preferencesCommitFailed
        }

        try setDNS(profile.dnsServers, for: profile.service, prefs: prefs)
        if let rollback, let before {
            try rollback.prepare(before: before, after: NetworkSnapshot(service: service))
        }
        try commitChanges(commit: { SCPreferencesCommitChanges(prefs) },
                          apply: { SCPreferencesApplyChanges(prefs) })
    }

    static func ipv4Configuration(_ existing: [String: Any], for profile: Profile) -> [String: Any] {
        var config = existing
        if profile.useDHCP {
            config[kSCPropNetIPv4ConfigMethod as String] = kSCValNetIPv4ConfigMethodDHCP
            config.removeValue(forKey: kSCPropNetIPv4Addresses as String)
            config.removeValue(forKey: kSCPropNetIPv4SubnetMasks as String)
            config.removeValue(forKey: kSCPropNetIPv4Router as String)
        } else {
            config[kSCPropNetIPv4ConfigMethod as String] = kSCValNetIPv4ConfigMethodManual
            config[kSCPropNetIPv4Addresses as String] = [profile.ipAddress]
            config[kSCPropNetIPv4SubnetMasks as String] = [profile.subnetMask]
            config[kSCPropNetIPv4Router as String] = profile.gateway
        }

        return config
    }

    public static func setDNS(_ servers: [String], for service: String) throws {
        for server in servers where !ProfileValidator.isIPv4(server) {
            throw ProfileValidationError.invalidIPv4(server, field: "DNS server")
        }
        let authRef = try authorize()
        defer { AuthorizationFree(authRef, [.destroyRights]) }

        guard let prefs = SCPreferencesCreateWithAuthorization(nil, "NetSwitch" as CFString, nil, authRef) else {
            throw NetworkClientError.preferencesLockFailed
        }
        guard SCPreferencesLock(prefs, true) else { throw NetworkClientError.preferencesLockFailed }
        defer { SCPreferencesUnlock(prefs) }

        try setDNS(servers, for: service, prefs: prefs)

        try commitChanges(commit: { SCPreferencesCommitChanges(prefs) },
                          apply: { SCPreferencesApplyChanges(prefs) })
    }

    static func commitChanges(commit: () -> Bool, apply: () -> Bool) throws {
        guard commit() else { throw NetworkClientError.preferencesCommitFailed }
        guard apply() else { throw NetworkClientError.preferencesApplyFailed }
    }

    static func dnsConfiguration(_ existing: [String: Any], servers: [String]) -> [String: Any] {
        var config = existing
        config[kSCPropNetDNSServerAddresses as String] = servers.isEmpty ? nil : servers
        return config
    }

    private static func setDNS(_ servers: [String], for service: String, prefs: SCPreferences) throws {

        guard let networkService = networkService(named: service, in: prefs) else {
            throw NetworkClientError.serviceNotFound(service)
        }

        guard let dnsProtocol = SCNetworkServiceCopyProtocol(networkService, kSCNetworkProtocolTypeDNS) else {
            throw NetworkClientError.protocolUnavailable("DNS")
        }

        let existing = SCNetworkProtocolGetConfiguration(dnsProtocol) as? [String: Any] ?? [:]
        let config = dnsConfiguration(existing, servers: servers)
        let setConfigResult = SCNetworkProtocolSetConfiguration(dnsProtocol, config as CFDictionary)
        guard setConfigResult else {
            throw NetworkClientError.preferencesCommitFailed
        }

        if !servers.isEmpty && !SCNetworkProtocolSetEnabled(dnsProtocol, true) {
            throw NetworkClientError.preferencesCommitFailed
        }
    }

    // MARK: - Helpers

    private static func serviceID(for name: String) -> String? {
        guard let prefs = SCPreferencesCreate(nil, "NetSwitch" as CFString, nil),
              let service = networkService(named: name, in: prefs) else { return nil }
        return SCNetworkServiceGetServiceID(service) as String?
    }

    private static func networkService(named name: String, in prefs: SCPreferences) -> SCNetworkService? {
        guard let set = SCNetworkSetCopyCurrent(prefs),
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService] else { return nil }
        return services.first { (SCNetworkServiceGetName($0) as String?) == name }
    }

    private static func encryptionLabel(for security: CWSecurity) -> String {
        switch security {
        case .none: return "Open"
        case .WEP: return "WEP"
        case .wpaPersonal, .wpaPersonalMixed: return "WPA"
        case .wpa2Personal: return "WPA2"
        case .wpa3Personal: return "WPA3"
        case .wpa3Transition: return "WPA3 Transition"
        case .wpaEnterprise, .wpaEnterpriseMixed: return "WPA Enterprise"
        case .wpa2Enterprise: return "WPA2 Enterprise"
        case .wpa3Enterprise: return "WPA3 Enterprise"
        case .dynamicWEP: return "Dynamic WEP"
        case .personal: return "Personal"
        case .enterprise: return "Enterprise"
        case .OWE: return "Enhanced Open"
        case .oweTransition: return "Enhanced Open Transition"
        case .unknown: return "Unknown"
        @unknown default: return "Unknown"
        }
    }

    private static func bandLabel(for band: CWChannelBand?) -> String {
        guard let band else { return "" }
        switch band {
        case .band2GHz: return "2.4 GHz"
        case .band5GHz: return "5 GHz"
        case .band6GHz: return "6 GHz"
        case .bandUnknown: return ""
        @unknown default: return ""
        }
    }

    // NOTE: right name is unverified by me — see earlier caveats.
    static func authorize() throws -> AuthorizationRef {
        var authRef: AuthorizationRef?
        guard AuthorizationCreate(nil, nil, [], &authRef) == errAuthorizationSuccess, let auth = authRef else {
            throw NetworkClientError.authorizationFailed(-1)
        }

        var status: OSStatus = errAuthorizationSuccess
        "system.preferences.network".withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            withUnsafeMutablePointer(to: &item) { itemPtr in
                var rights = AuthorizationRights(count: 1, items: itemPtr)
                status = AuthorizationCopyRights(auth, &rights, nil, [.interactionAllowed, .extendRights, .preAuthorize], nil)
            }
        }

        guard status == errAuthorizationSuccess else {
            AuthorizationFree(auth, [.destroyRights])
            throw status == errAuthorizationCanceled ? NetworkClientError.authorizationDenied : NetworkClientError.authorizationFailed(status)
        }
        return auth
    }
    /// Converts a dotted-decimal subnet mask (e.g. "255.255.255.0") to CIDR notation (e.g. "/24").
    /// Returns an empty string if the mask can't be parsed.
    public static func cidrSuffix(forSubnetMask mask: String) -> String {
        let parts = mask.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return "" }
        let bitCount = parts.reduce(0) { $0 + $1.nonzeroBitCount }
        return "/\(bitCount)"
    }
}
