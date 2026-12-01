import Foundation

public enum MoveDirection: Sendable {
    case up, down, left, right

    /// A turn back into the cell the snake just left. Rejected for the current tick.
    public func isOpposite(of other: MoveDirection) -> Bool {
        switch (self, other) {
        case (.up, .down), (.down, .up), (.left, .right), (.right, .left):
            return true
        default:
            return false
        }
    }
}

public struct SnakePoint: Hashable, Sendable {
    public var row: Int
    public var column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    func moved(_ direction: MoveDirection) -> SnakePoint {
        switch direction {
        case .up: return SnakePoint(row: row - 1, column: column)
        case .down: return SnakePoint(row: row + 1, column: column)
        case .left: return SnakePoint(row: row, column: column - 1)
        case .right: return SnakePoint(row: row, column: column + 1)
        }
    }
}

public enum FoodPlacement: Sendable {
    /// A random free cell. Used by the app.
    case random
    /// The first free cell in row-major order. Used by tests.
    case firstEmpty
}

public struct SnakeGame: Sendable {
    public static let size = 16

    /// Head is the first element.
    public private(set) var snake: [SnakePoint]
    public private(set) var food: SnakePoint
    public private(set) var direction: MoveDirection
    public private(set) var score: Int
    public private(set) var isGameOver = false

    private var placement: FoodPlacement
    private var queued: MoveDirection

    public init(placement: FoodPlacement = .random) {
        let mid = Self.size / 2
        snake = [
            SnakePoint(row: mid, column: mid),
            SnakePoint(row: mid, column: mid - 1),
            SnakePoint(row: mid, column: mid - 2),
        ]
        direction = .right
        queued = .right
        score = 0
        self.placement = placement
        food = Self.placeFood(avoiding: snake, placement: placement) ?? snake[0]
    }

    public init(
        snake: [SnakePoint],
        direction: MoveDirection,
        food: SnakePoint,
        score: Int = 0,
        placement: FoodPlacement = .firstEmpty
    ) {
        self.snake = snake
        self.direction = direction
        self.queued = direction
        self.food = food
        self.score = score
        self.placement = placement
    }

    public mutating func newGame() {
        self = SnakeGame(placement: placement)
    }

    /// Queues a turn. The opposite of the committed direction is ignored, so a
    /// 180-degree reversal cannot happen on the next tick.
    public mutating func setDirection(_ newDirection: MoveDirection) {
        guard !isGameOver else { return }
        guard !newDirection.isOpposite(of: direction) else { return }
        queued = newDirection
    }

    /// Advances one cell. Returns false when the game is already over or this
    /// step hits a wall or the snake's own body.
    @discardableResult
    public mutating func step() -> Bool {
        guard !isGameOver, let head = snake.first else {
            isGameOver = true
            return false
        }
        if !queued.isOpposite(of: direction) {
            direction = queued
        }
        let next = head.moved(direction)
        guard Self.inBounds(next) else {
            isGameOver = true
            return false
        }
        let eating = next == food
        // The tail moves away unless this step grows, so landing on it is legal.
        let hitsBody = snake.dropLast().contains(next)
        let hitsTail = eating && snake.last == next
        if hitsBody || hitsTail {
            isGameOver = true
            return false
        }
        snake.insert(next, at: 0)
        if eating {
            score += 1
            if let placed = Self.placeFood(avoiding: snake, placement: placement) {
                food = placed
            } else {
                isGameOver = true
            }
        } else {
            snake.removeLast()
        }
        return true
    }

    private static func inBounds(_ point: SnakePoint) -> Bool {
        point.row >= 0 && point.column >= 0 && point.row < size && point.column < size
    }

    private static func placeFood(avoiding snake: [SnakePoint], placement: FoodPlacement) -> SnakePoint? {
        let occupied = Set(snake)
        var empty: [SnakePoint] = []
        empty.reserveCapacity(size * size)
        for row in 0..<size {
            for column in 0..<size {
                let point = SnakePoint(row: row, column: column)
                if !occupied.contains(point) {
                    empty.append(point)
                }
            }
        }
        switch placement {
        case .random:
            return empty.randomElement()
        case .firstEmpty:
            return empty.first
        }
    }
}

/// The running match. Restarting clears the board and keeps the record.
public struct SnakeMatch: Sendable {
    public var game: SnakeGame
    public private(set) var best: Int

    public init(game: SnakeGame = SnakeGame(), best: Int = 0) {
        self.game = game
        self.best = best
    }

    public mutating func noteScore() {
        if game.score > best {
            best = game.score
        }
    }

    public mutating func restart() {
        game.newGame()
    }
}
