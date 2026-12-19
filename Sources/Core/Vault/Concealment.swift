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

/// Full hide/mask/reveal state of the secret layer so every transition sequence
/// (Hide -> reopen, Hide -> background, mask -> background, mask -> active,
/// mask -> recording, cancel lock, idle, screenshot) can be verified in Core.
public struct SecretLayerState: Equatable, Sendable {
    public var screen: CoverScreen
    public var mounted: Bool
    public var pageWarm: Bool
    public var concealed: Bool
    public var masked: Bool
    public var promptSuppressed: Bool
    public var showsPasswordPrompt: Bool

    public init(
        screen: CoverScreen = .game,
        mounted: Bool = false,
        pageWarm: Bool = false,
        concealed: Bool = false,
        masked: Bool = false,
        promptSuppressed: Bool = false,
        showsPasswordPrompt: Bool = false
    ) {
        self.screen = screen
        self.mounted = mounted
        self.pageWarm = pageWarm
        self.concealed = concealed
        self.masked = masked
        self.promptSuppressed = promptSuppressed
        self.showsPasswordPrompt = showsPasswordPrompt
    }

    /// True only when secret content (lock or Telegram) is actually visible on screen.
    public var isVisible: Bool {
        mounted && screen != .game && !concealed && !masked
    }
}

public enum SecretLayerEvent: Equatable, Sendable {
    case enterSecret(hasPassword: Bool, isCaptured: Bool)
    case unlock(hasPassword: Bool, isCaptured: Bool)
    case dismissPasswordPrompt
    case maskForSystemUI
    case unmaskAfterSystemUI(isCaptured: Bool)
    case conceal(ConcealTrigger, idleSeconds: TimeInterval = 0)
    case resetVault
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

    /// Advances the secret-layer lifecycle one event at a time.
    public static func transition(
        _ state: SecretLayerState,
        on event: SecretLayerEvent
    ) -> SecretLayerState {
        var next = state
        switch event {
        case .enterSecret(let hasPassword, let isCaptured):
            next.masked = false
            next.mounted = true
            switch SecretEntry.destination(hasPassword: hasPassword) {
            case .lock:
                next.screen = .lock
                next.showsPasswordPrompt = false
            case .messenger:
                next.screen = .messenger
                next.pageWarm = true
                next.showsPasswordPrompt = !hasPassword && !next.promptSuppressed
            }
            if CapturePolicy.hidesMessenger(isCaptured: isCaptured, didTakeScreenshot: false) {
                return transition(next, on: .conceal(.recordingOn))
            }
            next.concealed = false
            return next

        case .unlock(let hasPassword, let isCaptured):
            guard next.screen == .lock else { return next }
            next.masked = false
            next.mounted = true
            next.pageWarm = true
            next.screen = .messenger
            next.showsPasswordPrompt = !hasPassword && !next.promptSuppressed
            if CapturePolicy.hidesMessenger(isCaptured: isCaptured, didTakeScreenshot: false) {
                return transition(next, on: .conceal(.recordingOn))
            }
            next.concealed = false
            return next

        case .dismissPasswordPrompt:
            next.promptSuppressed = true
            next.showsPasswordPrompt = false
            return next

        case .maskForSystemUI:
            guard next.screen != .game, !next.concealed else { return next }
            next.masked = true
            return next

        case .unmaskAfterSystemUI(let isCaptured):
            guard next.masked else { return next }
            next.masked = false
            guard next.screen != .game else { return next }
            if CapturePolicy.hidesMessenger(isCaptured: isCaptured, didTakeScreenshot: false) {
                return transition(next, on: .conceal(.recordingOn))
            }
            return next

        case .conceal(let trigger, let idleSeconds):
            guard shouldHide(trigger, from: next.screen, idleSeconds: idleSeconds) else {
                return next
            }
            let blank = pageRetention(for: trigger) == .blank
            next.masked = false
            next.promptSuppressed = false
            next.showsPasswordPrompt = false
            next.screen = .game
            next.concealed = true
            if blank {
                next.pageWarm = false
                next.mounted = false
            } else if !next.pageWarm {
                next.mounted = false
            }
            return next

        case .resetVault:
            return SecretLayerState(
                screen: .game,
                mounted: false,
                pageWarm: false,
                concealed: true,
                masked: false,
                promptSuppressed: false,
                showsPasswordPrompt: false
            )
        }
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

    /// Hide, cancel, and idle leave the loaded page in memory.
    /// Leaving the app, a screenshot, or a recording wipes it.
    public static func pageRetention(for trigger: ConcealTrigger) -> PageRetention {
        switch trigger {
        case .hideButton, .cancel, .idle, .activeScene, .recordingOff:
            return .keep
        case .resignActive, .background, .terminate, .inactiveScene, .screenshot, .recordingOn:
            return .blank
        }
    }

    /// How long to wait before the next idle check. Never longer than a second,
    /// and sooner when the five-minute limit is about to expire.
    public static func pollDelay(
        idleSeconds: TimeInterval,
        limit: TimeInterval = idleLimit
    ) -> TimeInterval {
        let remaining = limit - idleSeconds
        if remaining <= 0 { return 1 }
        return min(1, remaining)
    }
}

public enum PageRetention: String, Equatable, Sendable {
    case keep
    case blank
}
