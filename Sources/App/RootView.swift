import Foundation
import SwiftUI
import UIKit
import PuzzleBoxCore

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        screens
            .task(id: router.screen) { await autoLockLoop() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    router.unmaskAfterSystemUI()
                case .inactive:
                    // A system alert, permission prompt, file picker or the app
                    // switcher is taking over. Mask the secret for the snapshot
                    // but keep its page and sheets alive.
                    router.maskForSystemUI()
                case .background:
                    router.conceal(for: .background)
                @unknown default:
                    router.conceal(for: .inactiveScene)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                router.maskForSystemUI()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                router.unmaskAfterSystemUI()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                router.conceal(for: .background)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                router.conceal(for: .terminate)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { note in
                let captured = (note.object as? UIScreen)?.isCaptured ?? false
                if CapturePolicy.hidesMessenger(isCaptured: captured, didTakeScreenshot: false) {
                    router.conceal(for: .recordingOn)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                if CapturePolicy.hidesMessenger(isCaptured: false, didTakeScreenshot: true) {
                    router.conceal(for: .screenshot)
                }
            }
    }

    private var screens: some View {
        ZStack {
            GameView()
                .allowsHitTesting(router.screen == .game)
                .accessibilityHidden(router.screen != .game)
            if router.secretLayerMounted {
                SecretOverlay(visible: router.screen != .game) {
                    SecretHost()
                        .environment(router)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(router.screen != .game)
                .accessibilityHidden(router.screen == .game)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(nil, value: router.screen)
    }

    private func autoLockLoop() async {
        guard router.screen != .game else { return }
        while !Task.isCancelled {
            let cover: CoverScreen
            switch router.screen {
            case .game: return
            case .lock: cover = .lock
            case .messenger: cover = .messenger
            }
            let idle = ProcessInfo.processInfo.systemUptime - router.lastActivity
            if Concealment.shouldHide(.idle, from: cover, idleSeconds: idle) {
                router.conceal(for: .idle)
                return
            }
            let delay = Concealment.pollDelay(idleSeconds: idle)
            try? await Task.sleep(for: .seconds(delay), clock: .continuous)
        }
    }
}

/// Reads the router itself, so the lock screen can turn into the site without
/// rebuilding the layer and reloading the page.
private struct SecretHost: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ZStack {
            if router.pageIsWarm || router.screen == .messenger {
                TelegramWebView()
                    .opacity(router.screen == .messenger ? 1 : 0)
                    .allowsHitTesting(router.screen == .messenger)
                    .accessibilityHidden(router.screen != .messenger)
            }
            if router.screen == .lock {
                LockScreenView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .background {
            // A SwiftUI drag gesture here steals taps from the toolbar and the
            // back button. This recognizer only notes the touch and then fails.
            if router.screen != .game {
                IdleTouchInstaller { router.lastActivity = ProcessInfo.processInfo.systemUptime }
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
