import Foundation

public enum CapturePolicy {
    /// A capture or an active recording leaves the messenger and returns to the game.
    public static func hidesMessenger(isCaptured: Bool, didTakeScreenshot: Bool) -> Bool {
        isCaptured || didTakeScreenshot
    }
}
