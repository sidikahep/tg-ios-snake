import Testing
@testable import PuzzleBoxCore

struct CapturePolicyTests {
    @Test func recordingOrScreenshotLeavesTheMessenger() {
        #expect(CapturePolicy.hidesMessenger(isCaptured: true, didTakeScreenshot: false))
        #expect(CapturePolicy.hidesMessenger(isCaptured: false, didTakeScreenshot: true))
        #expect(!CapturePolicy.hidesMessenger(isCaptured: false, didTakeScreenshot: false))
    }

    @Test func leavingTheForegroundConcealsTheSecret() {
        #expect(CapturePolicy.concealsWhenInactive(false))
        #expect(!CapturePolicy.concealsWhenInactive(true))
    }

    @Test func snapshotIsMaskedOnlyWhileTheSecretIsOpen() {
        #expect(CapturePolicy.masksSnapshot(secretIsOpen: true))
        #expect(!CapturePolicy.masksSnapshot(secretIsOpen: false))
    }
}
