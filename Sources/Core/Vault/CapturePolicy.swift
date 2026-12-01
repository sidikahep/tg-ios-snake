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
}
