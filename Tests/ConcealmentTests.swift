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
}
