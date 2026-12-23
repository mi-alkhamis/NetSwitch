import Foundation

public enum ProfileValidationError: LocalizedError, Equatable {
    case emptyName
    case emptyService
    case invalidIPv4(String, field: String)
    case invalidSubnetMask(String)
    case gatewayOutsideSubnet
    case incompleteStaticProfile

    public var errorDescription: String? {
        switch self {
        case .emptyName: "Profile name cannot be empty."
        case .emptyService: "Network service cannot be empty."
        case let .invalidIPv4(value, field): "\(field) '\(value)' is not a valid IPv4 address."
        case let .invalidSubnetMask(value): "Subnet mask '\(value)' is not a contiguous IPv4 subnet mask."
        case .gatewayOutsideSubnet: "Gateway must be in the same subnet as the IP address."
        case .incompleteStaticProfile: "A static profile needs an IP address, subnet mask, and gateway."
        }
    }
}

public enum ProfileValidator {
    public static func isIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { part in
            guard !part.isEmpty,
                  part.utf8.allSatisfy({ (48...57).contains($0) }),
                  (part.count == 1 || part.first != "0"),
                  let octet = Int(part) else { return false }
            return (0...255).contains(octet)
        }
    }

    public static func isSubnetMask(_ value: String) -> Bool {
        guard isIPv4(value), let mask = ipv4Value(value), mask != 0 else { return false }
        let inverted = ~mask
        return (inverted & (inverted &+ 1)) == 0
    }

    public static func validate(_ profile: Profile) throws {
        guard !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProfileValidationError.emptyName
        }
        guard !profile.service.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProfileValidationError.emptyService
        }
        if !profile.useDHCP {
            guard !profile.ipAddress.isEmpty, !profile.subnetMask.isEmpty, !profile.gateway.isEmpty else {
                throw ProfileValidationError.incompleteStaticProfile
            }
        }
        for (value, field) in [(profile.ipAddress, "IP address"), (profile.subnetMask, "Subnet mask"), (profile.gateway, "Gateway")] where !value.isEmpty {
            guard isIPv4(value) else { throw ProfileValidationError.invalidIPv4(value, field: field) }
        }
        if !profile.useDHCP {
            guard isSubnetMask(profile.subnetMask) else {
                throw ProfileValidationError.invalidSubnetMask(profile.subnetMask)
            }
            guard let address = ipv4Value(profile.ipAddress),
                  let mask = ipv4Value(profile.subnetMask),
                  let gateway = ipv4Value(profile.gateway),
                  (address & mask) == (gateway & mask) else {
                throw ProfileValidationError.gatewayOutsideSubnet
            }
        }
        for server in profile.dnsServers where !isIPv4(server) {
            throw ProfileValidationError.invalidIPv4(server, field: "DNS server")
        }
    }

    private static func ipv4Value(_ value: String) -> UInt32? {
        let octets = value.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt32($0) }
        guard octets.count == 4 else { return nil }
        return octets.reduce(UInt32(0)) { ($0 << 8) | $1 }
    }
}
