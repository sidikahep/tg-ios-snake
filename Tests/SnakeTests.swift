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
    }
}
