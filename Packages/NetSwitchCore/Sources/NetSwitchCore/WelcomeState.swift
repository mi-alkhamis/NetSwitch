import Combine
import Foundation

/// Automatic window presentation and banner dismissal are separate decisions.
@MainActor
public final class WelcomeState: ObservableObject {
    private enum Stage: String { case new, presented, finished }
    private static let key = "netSwitch.welcomeStage"
    private let defaults: UserDefaults
    @Published private var stage: Stage

    public init(defaults: UserDefaults = .standard, existingInstallation: @autoclosure () -> Bool) {
        self.defaults = defaults
        if let saved = defaults.string(forKey: Self.key).flatMap(Stage.init(rawValue:)) {
            stage = saved
        } else if existingInstallation() {
            stage = .finished
            defaults.set(Stage.finished.rawValue, forKey: Self.key)
        } else {
            stage = .new
        }
    }

    public var showsBanner: Bool { stage != .finished }

    public func shouldOpenWindow(backgroundLaunch: Bool, recovering: Bool) -> Bool {
        stage == .new && !backgroundLaunch && !recovering
    }

    public func windowPresented() {
        guard stage == .new else { return }
        stage = .presented
        defaults.set(stage.rawValue, forKey: Self.key)
    }

    public func finish() {
        guard stage != .finished else { return }
        stage = .finished
        defaults.set(stage.rawValue, forKey: Self.key)
    }
}
