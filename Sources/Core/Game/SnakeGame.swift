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
    public static let bonusValue = 3
    public static let bonusLifetime = 18

    /// Head is the first element.
    public private(set) var snake: [SnakePoint]
    public private(set) var food: SnakePoint
    public private(set) var bonus: SnakePoint?
    public private(set) var obstacles: [SnakePoint]
    public private(set) var direction: MoveDirection
    public private(set) var score: Int
    public private(set) var isGameOver = false

    private var placement: FoodPlacement
    private var queued: MoveDirection
    private var bonusLeft: Int

    /// Seconds between steps. Starts quick enough to answer a swipe and
    /// tightens as the score climbs, without dropping under a tenth of a second.
    public static func tickInterval(score: Int) -> TimeInterval {
        let steps = min(max(score, 0), 24)
        return 0.22 - Double(steps) * 0.005
    }

    /// A swipe finishes the current cell this soon, instead of jumping there.
    /// A remainder that is already shorter is left alone.
    public static let hurryLead: TimeInterval = 0.05

    public static func hurriedInterval(
        elapsed: TimeInterval,
        interval: TimeInterval,
        lead: TimeInterval = hurryLead
    ) -> TimeInterval {
        let safeElapsed = max(0, elapsed)
        let remaining = interval - safeElapsed
        if remaining <= lead { return interval }
        return safeElapsed + lead
    }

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
        bonus = nil
        bonusLeft = 0
        obstacles = []
        self.placement = placement
        food = Self.placeFood(avoiding: snake, placement: placement) ?? snake[0]
    }

    public init(
        snake: [SnakePoint],
        direction: MoveDirection,
        food: SnakePoint,
        score: Int = 0,
        placement: FoodPlacement = .firstEmpty,
        bonus: SnakePoint? = nil,
        obstacles: [SnakePoint] = []
    ) {
        self.snake = snake
        self.direction = direction
        self.queued = direction
        self.food = food
        self.score = score
        self.placement = placement
        self.bonus = bonus
        self.bonusLeft = bonus == nil ? 0 : Self.bonusLifetime
        self.obstacles = obstacles
    }

    public mutating func newGame() {
        self = SnakeGame(placement: placement)
    }

    /// Queues a turn. The opposite of the committed direction is ignored, so a
    /// 180-degree reversal cannot happen on the next tick. Returns whether the
    /// queue actually changed.
    @discardableResult
    public mutating func setDirection(_ newDirection: MoveDirection) -> Bool {
        guard !isGameOver else { return false }
        guard !newDirection.isOpposite(of: direction) else { return false }
        guard queued != newDirection else { return false }
        queued = newDirection
        return true
    }

    /// Advances one cell. Returns false when the game is already over or this
    /// step hits a wall, a rock, or the snake's own body.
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
        if obstacles.contains(next) {
            isGameOver = true
            return false
        }
        let eatingBonus = bonus == next
        let eating = next == food
        let growing = eating || eatingBonus
        // The tail moves away unless this step grows, so landing on it is legal.
        let hitsBody = snake.dropLast().contains(next)
        let hitsTail = growing && snake.last == next
        if hitsBody || hitsTail {
            isGameOver = true
            return false
        }
        snake.insert(next, at: 0)
        var spawnedBonus = false
        if eatingBonus {
            score += Self.bonusValue
            bonus = nil
            bonusLeft = 0
        } else if eating {
            score += 1
            if let placed = Self.placeFood(avoiding: blockedForFood(), placement: placement) {
                food = placed
            } else {
                isGameOver = true
            }
            if !isGameOver {
                let hadBonus = bonus != nil
                spawnExtras()
                spawnedBonus = !hadBonus && bonus != nil
            }
        } else {
            snake.removeLast()
        }
        // A bonus that just appeared keeps its full lifetime.
        if bonus != nil, !spawnedBonus {
            bonusLeft -= 1
            if bonusLeft <= 0 {
                bonus = nil
            }
        }
        return true
    }

    private func blockedForFood() -> [SnakePoint] {
        var cells = snake + obstacles
        if let bonus {
            cells.append(bonus)
        }
        return cells
    }

    /// Golden apples and rocks only appear in a real match, not in scripted tests.
    private mutating func spawnExtras() {
        guard placement == .random else { return }
        var blocked = Set(blockedForFood())
        blocked.insert(food)
        if score.isMultiple(of: 4), bonus == nil,
           let spot = Self.placeFood(avoiding: Array(blocked), placement: .random) {
            bonus = spot
            bonusLeft = Self.bonusLifetime
            blocked.insert(spot)
        }
        if score >= 6, score.isMultiple(of: 3), obstacles.count < 8,
           let rock = Self.placeRock(awayFrom: snake[0], blocked: blocked) {
            obstacles.append(rock)
        }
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

    private static func placeRock(awayFrom head: SnakePoint, blocked: Set<SnakePoint>) -> SnakePoint? {
        var far: [SnakePoint] = []
        for row in 0..<size {
            for column in 0..<size {
                let point = SnakePoint(row: row, column: column)
                if blocked.contains(point) { continue }
                let distance = abs(point.row - head.row) + abs(point.column - head.column)
                if distance >= 4 {
                    far.append(point)
                }
            }
        }
        return far.randomElement()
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

public struct TouchRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(x: Double, y: Double) -> Bool {
        guard width > 0, height > 0 else { return false }
        return x >= self.x && y >= self.y && x <= self.x + width && y <= self.y + height
    }
}

/// A swipe turns the snake. It never opens the secret: a touch that starts on
/// the record chip produces no direction, so the hold on that chip stays put.
public enum SwipeReading {
    public static let minimumDistance: Double = 14

    public static func direction(dx: Double, dy: Double) -> MoveDirection? {
        guard (dx * dx + dy * dy).squareRoot() >= minimumDistance else { return nil }
        if abs(dx) > abs(dy) {
            return dx > 0 ? .right : .left
        }
        return dy > 0 ? .down : .up
    }

    public static func turn(
        dx: Double,
        dy: Double,
        startX: Double,
        startY: Double,
        record: TouchRect
    ) -> MoveDirection? {
        guard !record.contains(x: startX, y: startY) else { return nil }
        return direction(dx: dx, dy: dy)
    }
}

public enum BoardMotion {
    /// The board only animates while a match is running on the game screen.
    public static func animates(isRunning: Bool, secretOpen: Bool) -> Bool {
        isRunning && !secretOpen
    }
}
