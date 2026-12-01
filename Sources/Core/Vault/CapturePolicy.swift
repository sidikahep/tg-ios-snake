import Foundation

public enum CapturePolicy {
    /// A capture or an active recording leaves the messenger and returns to the game.
    public static func hidesMessenger(isCaptured: Bool, didTakeScreenshot: Bool) -> Bool {
        if didTakeScreenshot {
            return Concealment.shouldHide(.screenshot, from: .messenger)
        }
        if isCaptured {
            return Concealment.shouldHide(.recordingOn, from: .messenger)
        }
        return Concealment.shouldHide(.recordingOff, from: .messenger)
    }

    /// Home, the app switcher, Control Centre, and any other inactive scene
    /// must already be showing the game.
    public static func concealsWhenInactive(_ isActive: Bool) -> Bool {
        Concealment.shouldHide(isActive ? .activeScene : .inactiveScene, from: .messenger)
    }

    /// A system snapshot is blanked only while a secret screen is open.
    /// The game itself stays visible, so the app switcher still looks like Snake.
    public static func masksSnapshot(secretIsOpen: Bool) -> Bool {
        secretIsOpen
    }

    /// Both sides must cover this fraction of the window before the secret is shown.
    public static let shieldCoverage = 0.85

    /// How the secret layer should treat the secure field on this layout pass.
    /// A full-size field with a small canvas is stretched and stays shielded.
    /// The shield is dropped only when the field itself never grows.
    public static func shieldFit(
        field: ViewSize,
        canvas: ViewSize,
        window: ViewSize,
        pass: Int
    ) -> ShieldFit {
        if covers(canvas, window: window) { return .show }
        if covers(field, window: window) {
            // A few passes are enough for the canvas to take the field's size.
            // After that, show the page at full size instead of a blank layer.
            if pass > 2 { return .hostUnshielded }
            return .stretchCanvas
        }
        let fieldLaidOut = field.width > 1 && field.height > 1
        if fieldLaidOut && pass > 2 { return .hostUnshielded }
        return .wait
    }

    private static func covers(_ size: ViewSize, window: ViewSize) -> Bool {
        guard window.width > 1, window.height > 1 else { return false }
        return size.width >= window.width * shieldCoverage
            && size.height >= window.height * shieldCoverage
    }
}

public struct ViewSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public enum ShieldFit: Equatable, Sendable {
    case stretchCanvas
    case wait
    case hostUnshielded
    case show
}
