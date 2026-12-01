import Testing
@testable import PuzzleBoxCore

struct CapturePolicyTests {
    @Test func recordingOrScreenshotLeavesTheMessenger() {
        #expect(CapturePolicy.hidesMessenger(isCaptured: true, didTakeScreenshot: false))
        #expect(CapturePolicy.hidesMessenger(isCaptured: false, didTakeScreenshot: true))
        #expect(!CapturePolicy.hidesMessenger(isCaptured: false, didTakeScreenshot: false))
    }
}
