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

    @Test func aFullFieldStretchesASmallCanvasAndKeepsTheShield() {
        let window = ViewSize(width: 390, height: 844)
        let stretching = CapturePolicy.shieldFit(
            field: window,
            canvas: ViewSize(width: 40, height: 20),
            window: window,
            pass: 2
        )
        let gaveUp = CapturePolicy.shieldFit(
            field: window,
            canvas: ViewSize(width: 40, height: 20),
            window: window,
            pass: 3
        )
        #expect(stretching == .stretchCanvas)
        #expect(gaveUp == .hostUnshielded)
    }

    @Test func anUnmeasuredFieldKeepsWaiting() {
        let fit = CapturePolicy.shieldFit(
            field: ViewSize(width: 0, height: 0),
            canvas: ViewSize(width: 0, height: 0),
            window: ViewSize(width: 390, height: 844),
            pass: 9
        )
        #expect(fit == .wait)
    }

    @Test func aFieldThatStaysSmallDropsTheShield() {
        let early = CapturePolicy.shieldFit(
            field: ViewSize(width: 40, height: 20),
            canvas: ViewSize(width: 40, height: 20),
            window: ViewSize(width: 390, height: 844),
            pass: 1
        )
        let late = CapturePolicy.shieldFit(
            field: ViewSize(width: 40, height: 20),
            canvas: ViewSize(width: 40, height: 20),
            window: ViewSize(width: 390, height: 844),
            pass: 3
        )
        #expect(early == .wait)
        #expect(late == .hostUnshielded)
    }

    @Test func aCanvasThatCoversTheWindowShowsTheSecret() {
        let window = ViewSize(width: 390, height: 844)
        let fit = CapturePolicy.shieldFit(
            field: ViewSize(width: 40, height: 20),
            canvas: window,
            window: window,
            pass: 9
        )
        #expect(fit == .show)
    }

    @Test func theSiteTitleDoesNotNameTelegram() {
        #expect(SecretChrome.navigationTitle.isEmpty)
        #expect(!SecretChrome.navigationTitle.localizedCaseInsensitiveContains("telegram"))
    }
}
