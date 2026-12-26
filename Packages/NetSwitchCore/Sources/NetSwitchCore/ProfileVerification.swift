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
        guard service == profile.service, configuredDNS == profile.dnsServers else { return false }
        // Automatic DNS may still have resolvers supplied by the network.
        if !profile.dnsServers.isEmpty && liveDNS != profile.dnsServers { return false }
        if profile.useDHCP {
            guard configuredMethod == kSCValNetIPv4ConfigMethodDHCP as String,
                  let leaseStart, leaseStart <= now,
                  leaseExpiration.map({ $0 > now }) ?? true,
                  ProfileValidator.isIPv4(ipAddress), ipAddress != "0.0.0.0",
                  !ipAddress.hasPrefix("169.254."),
                  ProfileValidator.isSubnetMask(subnetMask) else { return false }
            return true
        }
        return configuredMethod == kSCValNetIPv4ConfigMethodManual as String
            && ipAddress == profile.ipAddress && subnetMask == profile.subnetMask
            && gateway == profile.gateway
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
