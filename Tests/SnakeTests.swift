import Testing
@testable import PuzzleBoxCore

struct SnakeTests {
    private func straight(row: Int = 8, headColumn: Int = 8) -> [SnakePoint] {
        [
            SnakePoint(row: row, column: headColumn),
            SnakePoint(row: row, column: headColumn - 1),
            SnakePoint(row: row, column: headColumn - 2),
        ]
    }

    @Test func newGameStartsOffTheFood() {
        for placement in [FoodPlacement.random, .firstEmpty] {
            let game = SnakeGame(placement: placement)
            #expect(game.snake.count == 3)
            #expect(game.score == 0)
            #expect(!game.isGameOver)
            #expect(game.direction == .right)
            #expect(!game.snake.contains(game.food))
        }
        let placed = SnakeGame(placement: .firstEmpty)
        #expect(placed.food == SnakePoint(row: 0, column: 0))
    }

    @Test func wallEndsTheGameWithoutScoring() {
        var game = SnakeGame(
            snake: [
                SnakePoint(row: 0, column: 1),
                SnakePoint(row: 0, column: 2),
                SnakePoint(row: 0, column: 3),
            ],
            direction: .up,
            food: SnakePoint(row: 5, column: 5)
        )
        let moved = game.step()
        #expect(!moved)
        #expect(game.isGameOver)
        #expect(game.score == 0)
        #expect(game.snake[0] == SnakePoint(row: 0, column: 1))
        game.newGame()
        #expect(!game.isGameOver)
        #expect(game.score == 0)
        #expect(game.snake.count == 3)
    }

    @Test func hittingTheBodyEndsTheGame() {
        var game = SnakeGame(
            snake: [
                SnakePoint(row: 2, column: 2),
                SnakePoint(row: 2, column: 3),
                SnakePoint(row: 3, column: 3),
                SnakePoint(row: 3, column: 2),
                SnakePoint(row: 3, column: 1),
            ],
            direction: .down,
            food: SnakePoint(row: 0, column: 0)
        )
        let moved = game.step()
        #expect(!moved)
        #expect(game.isGameOver)
        #expect(game.score == 0)
    }

    @Test func landingOnTheTailIsLegalWhenNotEating() {
        var game = SnakeGame(
            snake: [
                SnakePoint(row: 1, column: 1),
                SnakePoint(row: 1, column: 2),
                SnakePoint(row: 2, column: 2),
                SnakePoint(row: 2, column: 1),
            ],
            direction: .down,
            food: SnakePoint(row: 0, column: 0)
        )
        let moved = game.step()
        #expect(moved)
        #expect(!game.isGameOver)
        #expect(game.snake[0] == SnakePoint(row: 2, column: 1))
        #expect(game.snake.count == 4)
    }

    @Test func foodGrowsTheSnakeAndScores() {
        var game = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 8, column: 9),
            placement: .firstEmpty
        )
        let tail = game.snake.last
        let moved = game.step()
        #expect(moved)
        #expect(game.score == 1)
        #expect(game.snake.count == 4)
        #expect(game.snake[0] == SnakePoint(row: 8, column: 9))
        #expect(game.snake.last == tail)
        #expect(!game.snake.contains(game.food))
        #expect(game.food == SnakePoint(row: 0, column: 0))
    }

    @Test func ordinaryStepKeepsTheLength() {
        var game = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 0, column: 0)
        )
        let tail = game.snake.last
        let moved = game.step()
        #expect(moved)
        #expect(game.score == 0)
        #expect(game.snake.count == 3)
        #expect(game.snake.last != tail)
        #expect(game.snake[0] == SnakePoint(row: 8, column: 9))
    }

    @Test func reverseWithinOneTickIsIgnored() {
        var game = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 0, column: 0)
        )
        game.setDirection(.left)
        let moved = game.step()
        #expect(moved)
        #expect(game.direction == .right)
        #expect(game.snake[0] == SnakePoint(row: 8, column: 9))
        #expect(!game.isGameOver)
    }

    @Test func aLegalTurnAfterARejectedReverseStillApplies() {
        var game = SnakeGame(
            snake: straight(row: 4, headColumn: 4),
            direction: .right,
            food: SnakePoint(row: 0, column: 0)
        )
        game.setDirection(.left)
        game.setDirection(.up)
        let moved = game.step()
        #expect(moved)
        #expect(game.direction == .up)
        #expect(game.snake[0] == SnakePoint(row: 3, column: 4))
    }

    @Test func restartClearsTheBoardAndKeepsTheRecord() {
        var match = SnakeMatch(
            game: SnakeGame(
                snake: straight(),
                direction: .right,
                food: SnakePoint(row: 8, column: 9),
                placement: .firstEmpty
            ),
            best: 0
        )
        let moved = match.game.step()
        #expect(moved)
        match.noteScore()
        #expect(match.best == 1)

        match.restart()
        #expect(match.best == 1)
        #expect(match.game.score == 0)
        #expect(!match.game.isGameOver)
        #expect(match.game.snake.count == 3)
        #expect(match.game.direction == .right)
        #expect(!match.game.snake.contains(match.game.food))
        #expect(match.game.bonus == nil)
        #expect(match.game.obstacles.isEmpty)
    }

    @Test func paceQuickensThenLevelsOff() {
        let slow = SnakeGame.tickInterval(score: 0)
        let mid = SnakeGame.tickInterval(score: 10)
        let fast = SnakeGame.tickInterval(score: 80)
        #expect(slow > mid)
        #expect(mid > fast)
        #expect(fast >= 0.10)
    }

    @Test func goldenAppleScoresThreeAndScriptedFoodStaysPlain() {
        var bonusGame = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 0, column: 0),
            bonus: SnakePoint(row: 8, column: 9)
        )
        let ateBonus = bonusGame.step()
        #expect(ateBonus)
        #expect(bonusGame.score == SnakeGame.bonusValue)
        #expect(bonusGame.snake.count == 4)
        #expect(bonusGame.bonus == nil)
        #expect(bonusGame.food == SnakePoint(row: 0, column: 0))

        var plain = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 8, column: 9),
            score: 3,
            placement: .firstEmpty
        )
        let ate = plain.step()
        #expect(ate)
        #expect(plain.score == 4)
        #expect(plain.bonus == nil)
        #expect(plain.obstacles.isEmpty)
    }

    @Test func aRealMatchDropsGoldAndThenRocks() {
        var gold = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 8, column: 9),
            score: 3,
            placement: .random
        )
        let ateGoldRound = gold.step()
        #expect(ateGoldRound)
        #expect(gold.score == 4)
        let dropped = gold.bonus
        #expect(dropped != nil)
        if let dropped {
            #expect(!gold.snake.contains(dropped))
        }
        #expect(gold.obstacles.isEmpty)

        var rocks = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 8, column: 9),
            score: 5,
            placement: .random
        )
        let ate = rocks.step()
        #expect(ate)
        #expect(rocks.score == 6)
        #expect(rocks.obstacles.count == 1)
        if let rock = rocks.obstacles.first {
            #expect(!rocks.snake.contains(rock))
        }
        #expect(rocks.bonus == nil)
    }

    @Test func aRockEndsTheRun() {
        var game = SnakeGame(
            snake: straight(),
            direction: .right,
            food: SnakePoint(row: 0, column: 0),
            obstacles: [SnakePoint(row: 8, column: 9)]
        )
        let moved = game.step()
        #expect(!moved)
        #expect(game.isGameOver)
        #expect(game.score == 0)
        #expect(game.snake[0] == SnakePoint(row: 8, column: 8))
    }

    @Test func goldenAppleExpiresIfIgnored() {
        var game = SnakeGame(
            snake: [
                SnakePoint(row: 8, column: 2),
                SnakePoint(row: 8, column: 1),
                SnakePoint(row: 8, column: 0),
            ],
            direction: .right,
            food: SnakePoint(row: 0, column: 5),
            bonus: SnakePoint(row: 0, column: 0)
        )
        for _ in 0..<13 {
            let moved = game.step()
            #expect(moved)
        }
        game.setDirection(.up)
        for _ in 0..<4 {
            let moved = game.step()
            #expect(moved)
        }
        #expect(game.bonus == SnakePoint(row: 0, column: 0))
        let last = game.step()
        #expect(last)
        #expect(game.bonus == nil)
        #expect(!game.isGameOver)
    }

    @Test func aShortSwipeDoesNotTurn() {
        #expect(SwipeReading.direction(dx: 5, dy: 5) == nil)
    }

    @Test func theStrongerAxisPicksTheDirection() {
        #expect(SwipeReading.direction(dx: 20, dy: 2) == .right)
        #expect(SwipeReading.direction(dx: -20, dy: 3) == .left)
        #expect(SwipeReading.direction(dx: 2, dy: 20) == .down)
        #expect(SwipeReading.direction(dx: 1, dy: -20) == .up)
        #expect(SwipeReading.direction(dx: 20, dy: 20) == .down)
    }

    @Test func aSwipeThatStartsOnTheRecordDoesNotTurn() {
        let record = TouchRect(x: 80, y: 40, width: 70, height: 44)
        #expect(SwipeReading.turn(dx: 40, dy: 0, startX: 100, startY: 60, record: record) == nil)
        #expect(SwipeReading.turn(dx: 40, dy: 0, startX: 10, startY: 200, record: record) == .right)
        let empty = TouchRect(x: 0, y: 0, width: 0, height: 0)
        #expect(SwipeReading.turn(dx: 40, dy: 0, startX: 10, startY: 200, record: empty) == .right)
    }

    @Test func aTurnFinishesTheCellInATwentiethOfASecond() {
        let lead = SnakeGame.hurryLead
        #expect(SnakeGame.hurriedInterval(elapsed: 0, interval: 0.22) == lead)
        #expect(SnakeGame.hurriedInterval(elapsed: 0.02, interval: 0.22) == 0.02 + lead)
        #expect(SnakeGame.hurriedInterval(elapsed: 0.20, interval: 0.22) == 0.22)
    }

    @Test func theBoardAnimatesOnlyDuringAVisibleMatch() {
        #expect(BoardMotion.animates(isRunning: true, secretOpen: false))
        #expect(!BoardMotion.animates(isRunning: false, secretOpen: false))
        #expect(!BoardMotion.animates(isRunning: true, secretOpen: true))
        #expect(!BoardMotion.animates(isRunning: false, secretOpen: true))
    }

    @Test func hittingTheTailWhileGrowingEndsTheGame() {
        var game = SnakeGame(
            snake: [
                SnakePoint(row: 1, column: 1),
                SnakePoint(row: 1, column: 2),
                SnakePoint(row: 2, column: 2),
                SnakePoint(row: 2, column: 1),
            ],
            direction: .down,
            food: SnakePoint(row: 2, column: 1)
        )
        let moved = game.step()
        #expect(!moved)
        #expect(game.isGameOver)
        #expect(game.score == 0)
    }

    @Test func directionIsIgnoredAfterGameOver() {
        var game = SnakeGame(
            snake: [SnakePoint(row: 0, column: 0)],
            direction: .up,
            food: SnakePoint(row: 5, column: 5)
        )
        let moved = game.step()
        #expect(!moved)
        #expect(game.isGameOver)
        let turned = game.setDirection(.right)
        #expect(!turned)
        #expect(game.direction == .up)
    }

    @Test func newGameKeepsScriptedPlacement() {
        var game = SnakeGame(placement: .firstEmpty)
        game.newGame()
        #expect(game.food == SnakePoint(row: 0, column: 0))
    }

    @Test func noteScoreNeverLowersTheRecord() {
        var match = SnakeMatch(
            game: SnakeGame(
                snake: straight(),
                direction: .right,
                food: SnakePoint(row: 0, column: 0)
            ),
            best: 7
        )
        match.noteScore()
        #expect(match.best == 7)
    }
}
