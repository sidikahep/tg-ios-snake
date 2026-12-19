import Foundation
import Testing
@testable import PuzzleBoxCore

struct ConcealCase: Hashable, Sendable, CustomTestStringConvertible {
    let trigger: ConcealTrigger
    let screen: CoverScreen
    let promptSuppressed: Bool
    let idleSeconds: TimeInterval
    /// Independent of `Concealment.shouldHide`. The suite fails if the two disagree.
    let expectHide: Bool

    var testDescription: String {
        "\(trigger.rawValue) from \(screen.rawValue), prompt \(promptSuppressed), idle \(idleSeconds)"
    }
}

enum ConcealRoster {
    static let cases: [ConcealCase] = make()

    private static func make() -> [ConcealCase] {
        var items: [ConcealCase] = []
        func add(
            _ trigger: ConcealTrigger,
            _ screen: CoverScreen,
            _ prompt: Bool,
            _ idle: TimeInterval,
            _ expectHide: Bool
        ) {
            guard items.count < 100 else { return }
            items.append(ConcealCase(
                trigger: trigger,
                screen: screen,
                promptSuppressed: prompt,
                idleSeconds: idle,
                expectHide: expectHide
            ))
        }

        let forcing: [ConcealTrigger] = [
            .hideButton, .cancel, .resignActive, .background, .terminate,
            .inactiveScene, .screenshot, .recordingOn,
        ]
        for trigger in forcing {
            for screen in CoverScreen.allCases {
                for prompt in [false, true] {
                    add(trigger, screen, prompt, 0, true)
                }
            }
        }
        for trigger in [ConcealTrigger.activeScene, .recordingOff] {
            for screen in CoverScreen.allCases {
                for prompt in [false, true] {
                    add(trigger, screen, prompt, 999, false)
                }
            }
        }
        for idle in [0.0, 1.0, 299.0, 300.0, 300.001, 301.0, 600.0, 3_600.0] {
            for screen in CoverScreen.allCases {
                for prompt in [false, true] {
                    add(.idle, screen, prompt, idle, screen != .game && idle > 300)
                }
            }
        }
        return items
    }
}

struct ConcealmentTests {
    @Test func theRosterIsOneHundredPaths() {
        #expect(ConcealRoster.cases.count == 100)
    }

    @Test(arguments: ConcealRoster.cases)
    func pathReturnsToTheGameOnlyWhenItMust(_ item: ConcealCase) {
        let before = ConcealSnapshot(screen: item.screen, promptSuppressed: item.promptSuppressed)
        let after = Concealment.apply(item.trigger, to: before, idleSeconds: item.idleSeconds)
        if item.expectHide {
            #expect(after.screen == .game)
            #expect(after.promptSuppressed == false)
        } else {
            #expect(after == before)
        }
    }

    @Test func fiveMinutesOnTheLockScreenClosesIt() {
        let after = Concealment.apply(
            .idle,
            to: ConcealSnapshot(screen: .lock, promptSuppressed: true),
            idleSeconds: 301
        )
        #expect(after.screen == .game)
        #expect(after.promptSuppressed == false)
    }

    @Test func theIdleLimitItselfDoesNotCloseYet() {
        let after = Concealment.apply(
            .idle,
            to: ConcealSnapshot(screen: .messenger, promptSuppressed: true),
            idleSeconds: 300
        )
        #expect(after.screen == .messenger)
        #expect(after.promptSuppressed)
    }

    @Test func theGameStaysUpHoweverLongItSitsIdle() {
        #expect(!Concealment.shouldHide(.idle, from: .game, idleSeconds: 86_400))
    }

    @Test func hidingKeepsTheLoadedPage() {
        for trigger in [ConcealTrigger.hideButton, .cancel, .idle, .activeScene, .recordingOff] {
            #expect(Concealment.pageRetention(for: trigger) == .keep)
        }
    }

    @Test func leavingOrACaptureBlanksThePage() {
        for trigger in [
            ConcealTrigger.resignActive, .background, .terminate,
            .inactiveScene, .screenshot, .recordingOn,
        ] {
            #expect(Concealment.pageRetention(for: trigger) == .blank)
        }
    }

    @Test func theIdleCheckWaitsAtMostASecond() {
        #expect(Concealment.pollDelay(idleSeconds: 0) == 1)
        #expect(Concealment.pollDelay(idleSeconds: 299.5) == 0.5)
        #expect(Concealment.pollDelay(idleSeconds: 301) == 1)
        #expect(Concealment.pollDelay(idleSeconds: 300) == 1)
    }

    @Test func hideButtonKeepsWarmPageButHidesScreenAndPromptAndReopensCleanly() {
        var state = SecretLayerState()
        state = Concealment.transition(state, on: .enterSecret(hasPassword: false, isCaptured: false))
        #expect(state.isVisible)
        #expect(state.screen == .messenger)
        #expect(state.showsPasswordPrompt)

        state = Concealment.transition(state, on: .conceal(.hideButton))
        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(state.concealed)
        #expect(state.pageWarm)
        #expect(state.mounted)
        #expect(!state.showsPasswordPrompt)

        // Re-entering after Hide restores the warm page without losing concealment invariants.
        state = Concealment.transition(state, on: .enterSecret(hasPassword: false, isCaptured: false))
        #expect(state.isVisible)
        #expect(state.screen == .messenger)
        #expect(state.showsPasswordPrompt)
    }

    @Test func hideThenBackgroundWipesWarmPageAndUnmountsOverlay() {
        var state = SecretLayerState()
        state = Concealment.transition(state, on: .enterSecret(hasPassword: true, isCaptured: false))
        state = Concealment.transition(state, on: .unlock(hasPassword: true, isCaptured: false))
        #expect(state.isVisible)

        state = Concealment.transition(state, on: .conceal(.hideButton))
        #expect(!state.isVisible)
        #expect(state.pageWarm)
        #expect(state.mounted)

        // Going to background even AFTER Hide must blank the hidden warm page.
        state = Concealment.transition(state, on: .conceal(.background))
        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(!state.pageWarm)
        #expect(!state.mounted)
    }

    @Test func hideThenScreenshotOrRecordingWipesWarmPage() {
        for trigger in [ConcealTrigger.screenshot, .recordingOn, .terminate] {
            var state = SecretLayerState()
            state = Concealment.transition(state, on: .enterSecret(hasPassword: false, isCaptured: false))
            state = Concealment.transition(state, on: .conceal(.hideButton))
            #expect(state.pageWarm)

            state = Concealment.transition(state, on: .conceal(trigger))
            #expect(!state.isVisible)
            #expect(!state.pageWarm)
            #expect(!state.mounted)
        }
    }

    @Test func appSwitcherSwipeResignActiveClosesToGameAndBlanksPage() {
        for trigger in [ConcealTrigger.resignActive, .inactiveScene, .background] {
            var state = SecretLayerState()
            state = Concealment.transition(state, on: .enterSecret(hasPassword: true, isCaptured: false))
            state = Concealment.transition(state, on: .unlock(hasPassword: true, isCaptured: false))
            #expect(state.isVisible)

            // Swiping up to the app switcher fires resignActive/inactiveScene.
            // Coming straight back to the app must land on Snake, never Telegram.
            state = Concealment.transition(state, on: .conceal(trigger))
            #expect(!state.isVisible)
            #expect(state.screen == .game)
            #expect(!state.pageWarm)
            #expect(!state.mounted)

            // Becoming active again keeps Snake on screen.
            state = Concealment.transition(state, on: .conceal(.activeScene))
            #expect(!state.isVisible)
            #expect(state.screen == .game)
            #expect(!state.mounted)
        }
    }

    @Test func appSwitcherSwipeWhileOnLockScreenClosesLockToGame() {
        var state = SecretLayerState()
        state = Concealment.transition(state, on: .enterSecret(hasPassword: true, isCaptured: false))
        #expect(state.screen == .lock)
        #expect(state.isVisible)

        state = Concealment.transition(state, on: .conceal(.resignActive))
        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(!state.mounted)

        // Late unlock after resignActive must be ignored.
        state = Concealment.transition(state, on: .unlock(hasPassword: true, isCaptured: false))
        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(!state.mounted)
    }

    @Test func appSwitcherFollowedByBackgroundAndReturnStaysOnGame() {
        var state = SecretLayerState()
        state = Concealment.transition(state, on: .enterSecret(hasPassword: false, isCaptured: false))
        #expect(state.isVisible)

        state = Concealment.transition(state, on: .conceal(.resignActive))
        state = Concealment.transition(state, on: .conceal(.inactiveScene))
        state = Concealment.transition(state, on: .conceal(.background))
        state = Concealment.transition(state, on: .conceal(.activeScene))

        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(!state.pageWarm)
        #expect(!state.mounted)
    }

    @Test func cancelOnColdLockUnmountsOverlayAndLateUnlockIsIgnored() {
        var state = SecretLayerState()
        state = Concealment.transition(state, on: .enterSecret(hasPassword: true, isCaptured: false))
        #expect(state.screen == .lock)
        #expect(state.isVisible)

        state = Concealment.transition(state, on: .conceal(.cancel))
        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(!state.pageWarm)
        #expect(!state.mounted)

        // A slow PBKDF2 unlock finishing after Cancel/background must not reopen Telegram.
        state = Concealment.transition(state, on: .unlock(hasPassword: true, isCaptured: false))
        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(!state.pageWarm)
        #expect(!state.mounted)
    }

    @Test func enterSecretWhileScreenIsCapturedImmediatelyConceals() {
        for hasPassword in [false, true] {
            var state = SecretLayerState()
            state = Concealment.transition(state, on: .enterSecret(hasPassword: hasPassword, isCaptured: true))
            #expect(!state.isVisible)
            #expect(state.screen == .game)
            #expect(!state.pageWarm)
            #expect(!state.mounted)
        }
    }

    @Test func idleAfterPasswordSetReturnsToGameAndNextEntryRequiresLock() {
        var state = SecretLayerState()
        state = Concealment.transition(state, on: .enterSecret(hasPassword: true, isCaptured: false))
        state = Concealment.transition(state, on: .unlock(hasPassword: true, isCaptured: false))
        state = Concealment.transition(state, on: .conceal(.idle, idleSeconds: 301))
        #expect(!state.isVisible)
        #expect(state.screen == .game)
        #expect(state.pageWarm)

        // Next entry must stop at lock, not jump straight into messenger.
        state = Concealment.transition(state, on: .enterSecret(hasPassword: true, isCaptured: false))
        #expect(state.screen == .lock)
        #expect(state.isVisible)
        #expect(!state.showsPasswordPrompt)
    }
}
