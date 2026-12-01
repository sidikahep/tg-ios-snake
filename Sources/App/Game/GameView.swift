import SwiftUI
import UIKit
import PuzzleBoxCore

struct GameView: View {
    @Environment(AppRouter.self) private var router
    @State private var play = SnakePlay()

    var body: some View {
        VStack(spacing: 20) {
            header
            board
            Text("Свайп — поворот. Не врежьтесь в стену и в себя.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
        .onAppear { play.start() }
        .onDisappear { play.stop() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("Змейка")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Spacer()
            scoreBox("СЧЁТ", play.match.game.score)
            recordBox
            Button("Заново") { play.restart() }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: 380)
    }

    /// Holding the record tile for five seconds is the only way in.
    /// The board's swipe recognizer is separate and cannot start this hold.
    private var recordBox: some View {
        scoreBox("РЕКОРД", play.match.best)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 5, maximumDistance: 24) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                router.enterSecret()
            }
    }

    private func scoreBox(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text("\(value)").font(.headline.monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minWidth: 64)
        .fixedSize(horizontal: true, vertical: false)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private var board: some View {
        let game = play.match.game
        return ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(red: 0.11, green: 0.33, blue: 0.18))
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: SnakeGame.size),
                spacing: 2
            ) {
                ForEach(0..<(SnakeGame.size * SnakeGame.size), id: \.self) { index in
                    SnakeCell(
                        kind: cellKind(
                            SnakePoint(row: index / SnakeGame.size, column: index % SnakeGame.size),
                            in: game
                        )
                    )
                }
            }
            .padding(8)
            if game.isGameOver {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.ultraThinMaterial)
                VStack(spacing: 12) {
                    Text("Игра окончена").font(.title2.bold())
                    Button("Ещё раз") { play.restart() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(maxWidth: 380)
        .aspectRatio(1, contentMode: .fit)
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if abs(dx) > abs(dy) {
                        play.turn(dx > 0 ? .right : .left)
                    } else {
                        play.turn(dy > 0 ? .down : .up)
                    }
                }
        )
    }

    private func cellKind(_ point: SnakePoint, in game: SnakeGame) -> SnakeCell.Kind {
        if game.snake.first == point { return .head }
        if game.snake.contains(point) { return .body }
        if game.food == point { return .food }
        return .empty
    }
}

private struct SnakeCell: View {
    enum Kind {
        case empty, body, head, food
    }

    let kind: Kind

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .aspectRatio(1, contentMode: .fit)
    }

    private var color: Color {
        switch kind {
        case .empty:
            return Color.white.opacity(0.06)
        case .body:
            return Color(red: 0.45, green: 0.82, blue: 0.34)
        case .head:
            return Color(red: 0.78, green: 0.93, blue: 0.42)
        case .food:
            return Color(red: 0.90, green: 0.24, blue: 0.21)
        }
    }
}

@MainActor
@Observable
final class SnakePlay {
    var match: SnakeMatch
    private var loop: Task<Void, Never>?

    init() {
        let best = UserDefaults.standard.integer(forKey: "bestScore")
        match = SnakeMatch(best: best)
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 180_000_000)
                if Task.isCancelled { break }
                self?.tick()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func turn(_ direction: MoveDirection) {
        var next = match
        next.game.setDirection(direction)
        match = next
    }

    func restart() {
        var next = match
        next.restart()
        match = next
    }

    private func tick() {
        guard !match.game.isGameOver else { return }
        var next = match
        let moved = next.game.step()
        let previousBest = next.best
        if moved {
            next.noteScore()
        }
        match = next
        if next.best != previousBest {
            UserDefaults.standard.set(next.best, forKey: "bestScore")
        }
    }
}
