import Foundation

public enum CoverScreen: String, Equatable, Sendable, CaseIterable {
    case game
    case lock
    case messenger
}

public enum ConcealTrigger: String, Equatable, Sendable, CaseIterable {
    case hideButton
    case cancel
    case resignActive
    case background
    case terminate
    case inactiveScene
    case activeScene
    case screenshot
    case recordingOn
    case recordingOff
    case idle
}

public struct ConcealSnapshot: Equatable, Sendable {
    public var screen: CoverScreen
    public var promptSuppressed: Bool

    public init(screen: CoverScreen, promptSuppressed: Bool) {
        self.screen = screen
        self.promptSuppressed = promptSuppressed
    }
}

public enum Concealment {
    /// Seconds without a touch before a secret screen must close.
    public static let idleLimit: TimeInterval = 300

    /// The screen and the password prompt after one concealment event.
    public static func apply(
        _ trigger: ConcealTrigger,
        to state: ConcealSnapshot,
        idleSeconds: TimeInterval = 0
    ) -> ConcealSnapshot {
        guard shouldHide(trigger, from: state.screen, idleSeconds: idleSeconds) else {
            return state
        }
        return ConcealSnapshot(screen: .game, promptSuppressed: false)
    }

    /// True when this event must leave the snake on screen and drop the prompt.
    public static func shouldHide(
        _ trigger: ConcealTrigger,
        from screen: CoverScreen,
        idleSeconds: TimeInterval = 0
    ) -> Bool {
        switch trigger {
        case .activeScene, .recordingOff:
            return false
        case .idle:
            return screen != .game && idleSeconds > idleLimit
        case .hideButton, .cancel, .resignActive, .background, .terminate,
             .inactiveScene, .screenshot, .recordingOn:
            return true
        }
    }
}
