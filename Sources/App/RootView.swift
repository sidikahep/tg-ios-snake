import SwiftUI
import UIKit
import PuzzleBoxCore

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        screens
            .task { await autoLockLoop() }
            .onChange(of: scenePhase) { _, phase in
                // Leaving the foreground for any reason — home, app switcher,
                // Control Centre, a system sheet — closes the site at once.
                if phase != .active {
                    router.hide()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { note in
                let captured = (note.object as? UIScreen)?.isCaptured ?? false
                if CapturePolicy.hidesMessenger(isCaptured: captured, didTakeScreenshot: false) {
                    router.hide()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                if CapturePolicy.hidesMessenger(isCaptured: false, didTakeScreenshot: true) {
                    router.hide()
                }
            }
    }

    private var screens: some View {
        Group {
            switch router.screen {
            case .game:
                GameView()
            case .lock:
                LockScreenView()
            case .messenger:
                TelegramWebView()
            }
        }
        .background {
            // A SwiftUI drag gesture here steals taps from the toolbar and the
            // back button. This recognizer only notes the touch and then fails.
            if router.screen == .messenger {
                IdleTouchInstaller { router.lastActivity = Date() }
            }
        }
    }

    private func autoLockLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if router.screen == .messenger,
               Date().timeIntervalSince(router.lastActivity) > 300 {
                router.hide()
            }
        }
    }
}

/// Notes a touch anywhere in the window, then fails so buttons and the back
/// gesture still receive it. Installed only while the site is open.
private struct IdleTouchInstaller: UIViewRepresentable {
    var onTouch: () -> Void

    func makeUIView(context: Context) -> IdleTouchView {
        let view = IdleTouchView()
        view.onTouch = onTouch
        return view
    }

    func updateUIView(_ view: IdleTouchView, context: Context) {
        view.onTouch = onTouch
    }
}

private final class IdleTouchView: UIView, UIGestureRecognizerDelegate {
    var onTouch: (() -> Void)?
    private var recognizer: IdleTouchRecognizer?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window {
            guard recognizer == nil else { return }
            let recognizer = IdleTouchRecognizer()
            recognizer.onTouch = { [weak self] in self?.onTouch?() }
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            window.addGestureRecognizer(recognizer)
            self.recognizer = recognizer
        } else if let recognizer {
            recognizer.view?.removeGestureRecognizer(recognizer)
            self.recognizer = nil
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

private final class IdleTouchRecognizer: UIGestureRecognizer {
    var onTouch: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        onTouch?()
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
