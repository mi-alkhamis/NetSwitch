import Foundation
import SystemConfiguration

extension NetworkInfo {
    /// Only a unique match can identify a profile after launch. A confirmed
    /// selection breaks ties while its settings still match the live service.
    public func activeProfile(in profiles: [Profile], preferredID: UUID? = nil, now: Date = Date()) -> Profile? {
        let candidates = profiles.filter { matches($0, now: now) }
        if candidates.count == 1 { return candidates.first }
        return candidates.first { $0.id == preferredID }
    }

    public func matches(_ profile: Profile, now: Date = Date()) -> Bool {
        verificationMismatch(profile, now: now) == nil
    }

    public func verificationMismatch(_ profile: Profile, now: Date = Date()) -> String? {
        guard service == profile.service else { return "network service" }
        guard configuredDNS == profile.dnsServers else { return "saved DNS settings" }
        guard setupDNS == profile.dnsServers else { return "applied DNS settings" }
        if profile.useDHCP {
            guard configuredMethod == kSCValNetIPv4ConfigMethodDHCP as String else { return "DHCP mode" }
            guard let leaseStart, leaseStart <= now,
                  leaseExpiration.map({ $0 > now }) ?? true else { return "DHCP lease" }
            guard isConnected else { return "DHCP address" }
            guard ProfileValidator.isSubnetMask(subnetMask) else { return "subnet mask" }
        } else {
            guard configuredMethod == kSCValNetIPv4ConfigMethodManual as String else { return "manual IPv4 mode" }
            guard ipAddress == profile.ipAddress else { return "IP address" }
            guard subnetMask == profile.subnetMask else { return "subnet mask" }
            guard gateway == profile.gateway else { return "gateway" }
        }
        return nil
    }
}

public enum ProfileVerification {
    @MainActor
    public static func applyAndVerify(
        _ profile: Profile,
        apply: () async throws -> Void,
        wait: () async throws -> Void = { try await Task.sleep(nanoseconds: 500_000_000) },
        refresh: () async -> NetworkInfo?
    ) async throws -> Bool {
        try await apply()
        for _ in 0..<8 {
            try await wait()
            if let info = await refresh(), info.matches(profile) { return true }
        }
        return false
    }
}
