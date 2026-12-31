import Foundation
import NetSwitchCore

struct ProfileStoreStartup {
    let store: ProfileStore
    let alert: AppAlert?
}

enum ProfileStoreBootstrapper {
    static func bootstrap(fileURL: URL? = nil) -> ProfileStoreStartup {
        do {
            let url = try fileURL ?? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("NetSwitch/profiles.json")
            let (store, backup) = try ProfileStore.openRecovering(fileURL: url)
            let alert = backup.map {
                AppAlert(kind: .error, title: "Saved Profiles Could Not Be Loaded",
                         message: "NetSwitch started with an empty list. Your original file is at \($0.path)")
            }
            return ProfileStoreStartup(store: store, alert: alert)
        } catch {
            return ProfileStoreStartup(
                store: .inMemory(),
                alert: AppAlert(kind: .error, title: "Profile Storage Is Unavailable",
                                message: error.localizedDescription)
            )
        }
    }
}
