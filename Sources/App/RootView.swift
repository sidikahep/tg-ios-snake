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
                // scenePhase can update after the app-switcher snapshot.
                // willResignActive below closes the site earlier than that.
                if CapturePolicy.concealsWhenInactive(phase == .active) {
                    router.hide()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                router.hide()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                router.hide()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                router.hide()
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
        ZStack {
            GameView()
                .allowsHitTesting(router.screen == .game)
                .accessibilityHidden(router.screen != .game)
            if router.screen != .game {
                SecretOverlay {
                    SecretHost()
                        .environment(router)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(nil, value: router.screen)
    }

    private func autoLockLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            let cover: CoverScreen
            switch router.screen {
            case .game: cover = .game
            case .lock: cover = .lock
            case .messenger: cover = .messenger
            }
            let idle = Date().timeIntervalSince(router.lastActivity)
            if Concealment.shouldHide(.idle, from: cover, idleSeconds: idle) {
                router.hide()
            }
        }
    }
}

/// Reads the router itself, so the lock screen can turn into the site without
/// rebuilding the layer and reloading the page.
private struct SecretHost: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        Group {
            switch router.screen {
            case .lock:
                LockScreenView()
            case .messenger:
                TelegramWebView()
            case .game:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .background {
            // A SwiftUI drag gesture here steals taps from the toolbar and the
            // back button. This recognizer only notes the touch and then fails.
            if router.screen != .game {
                IdleTouchInstaller { router.lastActivity = Date() }
            }
        }
    }
}

/// Notes a touch anywhere in the window, then fails so buttons and the back
/// gesture still receive it. Installed while the lock screen or the site is open.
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
