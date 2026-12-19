import SwiftUI
import UIKit
import PuzzleBoxCore

struct GameView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var play = SnakePlay()
    @State private var turnedThisDrag = false
    @State private var dragOrigin: CGPoint?
    @State private var lastSecretAttempt: TimeInterval = -10
    @State private var recordFrame = TouchRect(x: 0, y: 0, width: 0, height: 0)

    var body: some View {
        VStack(spacing: 18) {
            header
            board
            Text(play.isRunning
                 ? "Яблоко +1, золотое +3. С шестого яблока — камни, и темп растёт."
                 : "Свайп — старт и поворот. В стену, в камень и в себя врезаться нельзя.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
                .simultaneousGesture(playSwipe)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            backdrop
                .contentShape(Rectangle())
                .simultaneousGesture(playSwipe)
        }
        .coordinateSpace(name: "game")
        .onPreferenceChange(RecordFrameKey.self) { frame in
            recordFrame = TouchRect(
                x: Double(frame.origin.x),
                y: Double(frame.origin.y),
                width: Double(frame.size.width),
                height: Double(frame.size.height)
            )
        }
        .onAppear { syncPlayLoop() }
        .onDisappear { play.suspend() }
        .onChange(of: router.screen) { _, _ in syncPlayLoop() }
        .onChange(of: scenePhase) { _, _ in syncPlayLoop() }
    }

    /// Turns the snake from anywhere on the game. A touch that starts on the
    /// record chip is ignored here: only the five-second hold on that chip opens the site.
    private var playSwipe: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("game"))
            .onChanged { value in
                if dragOrigin != value.startLocation {
                    dragOrigin = value.startLocation
                    turnedThisDrag = false
                }
                guard !turnedThisDrag else { return }
                guard let direction = SwipeReading.turn(
                    dx: Double(value.translation.width),
                    dy: Double(value.translation.height),
                    startX: Double(value.startLocation.x),
                    startY: Double(value.startLocation.y),
                    record: recordFrame
                ) else { return }
                turnedThisDrag = true
                play.turn(direction)
            }
            .onEnded { _ in
                turnedThisDrag = false
                dragOrigin = nil
            }
    }

    /// The board stays mounted under the secret screen so a snapshot still
    /// shows Snake. The loop itself must not keep scoring while that screen is up.
    private func syncPlayLoop() {
        if router.screen == .game, scenePhase == .active {
            play.resumeIfNeeded()
        } else {
            play.suspend()
        }
    }

    private var backdrop: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.05, green: 0.10, blue: 0.07), Color(red: 0.02, green: 0.05, blue: 0.04)]
                : [Color(red: 0.90, green: 0.96, blue: 0.91), Color(red: 0.78, green: 0.90, blue: 0.80)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text("Snake")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.13, green: 0.45, blue: 0.24))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 8)
                Button {
                    play.togglePause()
                } label: {
                    Image(systemName: play.isRunning ? "pause.fill" : "play.fill")
                }
                .accessibilityLabel(play.isRunning ? "Пауза" : "Продолжить")
                .buttonStyle(.glass)
                Button("Заново") { play.restart() }
                    .buttonStyle(.glass)
            }
            .simultaneousGesture(playSwipe)
            HStack(spacing: 10) {
                scoreBox("СЧЁТ", play.match.game.score, tint: play.match.game.bonus == nil ? nil : .yellow)
                    .simultaneousGesture(playSwipe)
                recordBox
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: 420)
    }

    /// Same size as the score chip. The hold lives on this chip only, so the
    /// tile does not stretch across the row, and the finger still has a real frame.
    private var recordBox: some View {
        scoreBox("РЕКОРД", play.match.best, tint: nil)
            .overlay {
                GeometryReader { geo in
                    RecordHold(seconds: 5, onFire: openSecret)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .background {
                GeometryReader { geo in
                    Color.clear.preference(
                        key: RecordFrameKey.self,
                        value: geo.frame(in: .named("game"))
                    )
                }
            }
    }

    private func openSecret() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSecretAttempt > 1 else { return }
        lastSecretAttempt = now
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        router.enterSecret()
    }

    private func scoreBox(_ label: String, _ value: Int, tint: Color?) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text("\(value)")
                .font(.headline.monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(tint ?? .primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minWidth: 58)
        .fixedSize(horizontal: true, vertical: false)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var board: some View {
        let secretOpen = router.screen != .game
        let animating = BoardMotion.animates(isRunning: play.isRunning, secretOpen: secretOpen)
        return Group {
            if animating {
                TimelineView(.animation) { timeline in
                    boardLayers(at: timeline.date)
                }
            } else {
                boardLayers(at: .now)
            }
        }
        .frame(maxWidth: 420)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
        .simultaneousGesture(playSwipe)
    }

    private func boardLayers(at date: Date) -> some View {
        let game = play.match.game
        return ZStack {
            SnakeBoard(
                game: game,
                previous: play.previousSnake,
                progress: play.progress(at: date),
                time: date
            )
            if game.isGameOver {
                gameOver
            }
        }
    }

    private var gameOver: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.ultraThinMaterial)
            VStack(spacing: 8) {
                Text("Игра окончена")
                    .font(.title2.bold())
                Text("\(play.match.game.score)")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                if play.didBeatRecord {
                    Text("Новый рекорд")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(red: 0.16, green: 0.55, blue: 0.28))
                }
                Button("Ещё раз") { play.restart() }
                    .buttonStyle(.glassProminent)
                    .tint(Color(red: 0.18, green: 0.55, blue: 0.28))
                    .padding(.top, 6)
            }
        }
    }
}

private struct RecordFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 {
            value = next
        }
    }
}

/// Five-second press on the record tile. The view stays put while the snake
/// redraws, and a resting finger may drift without cancelling the hold.
/// This is the only control that opens the site.
private struct RecordHold: UIViewRepresentable {
    var seconds: TimeInterval
    var onFire: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFire: onFire)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = true
        view.backgroundColor = .clear
        view.isOpaque = false
        let press = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.fire(_:))
        )
        press.minimumPressDuration = seconds
        press.allowableMovement = 220
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onFire = onFire
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 72, height: 44))
    }

    @MainActor
    final class Coordinator: NSObject {
        var onFire: () -> Void

        init(onFire: @escaping () -> Void) {
            self.onFire = onFire
        }

        @objc func fire(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began else { return }
            onFire()
        }
    }
}

private struct SnakeBoard: View {
    var game: SnakeGame
    var previous: [SnakePoint]
    var progress: CGFloat
    var time: Date

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            let board = CGRect(origin: origin, size: CGSize(width: side, height: side))
            let field = Path(roundedRect: board, cornerRadius: 26)
            context.fill(
                field,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.09, green: 0.32, blue: 0.18),
                        Color(red: 0.05, green: 0.20, blue: 0.12),
                    ]),
                    startPoint: CGPoint(x: board.minX, y: board.minY),
                    endPoint: CGPoint(x: board.maxX, y: board.maxY)
                )
            )

            let inset: CGFloat = 10
            let cell = (side - inset * 2) / CGFloat(SnakeGame.size)
            let gridOrigin = CGPoint(x: origin.x + inset, y: origin.y + inset)
            drawChecker(in: &context, origin: gridOrigin, cell: cell)
            for rock in game.obstacles {
                drawRock(at: center(rock, origin: gridOrigin, cell: cell), cell: cell, in: &context)
            }
            let pulse = 1 + 0.07 * sin(time.timeIntervalSinceReferenceDate * 4)
            drawApple(at: center(game.food, origin: gridOrigin, cell: cell), cell: cell * pulse, in: &context)
            if let bonus = game.bonus {
                let glow = 1 + 0.12 * sin(time.timeIntervalSinceReferenceDate * 7)
                drawBonus(at: center(bonus, origin: gridOrigin, cell: cell), cell: cell * glow, in: &context)
            }
            drawSnake(origin: gridOrigin, cell: cell, in: &context)
        }
    }

    private func drawChecker(in context: inout GraphicsContext, origin: CGPoint, cell: CGFloat) {
        for row in 0..<SnakeGame.size {
            for column in 0..<SnakeGame.size where (row + column).isMultiple(of: 2) {
                let rect = CGRect(
                    x: origin.x + CGFloat(column) * cell,
                    y: origin.y + CGFloat(row) * cell,
                    width: cell,
                    height: cell
                )
                context.fill(Path(rect), with: .color(.white.opacity(0.035)))
            }
        }
    }

    private func drawSnake(origin: CGPoint, cell: CGFloat, in context: inout GraphicsContext) {
        let count = game.snake.count
        guard count > 0 else { return }
        for index in stride(from: count - 1, through: 0, by: -1) {
            let spot = visualPoint(index, origin: origin, cell: cell)
            let depth = count == 1 ? 1 : 1 - CGFloat(index) / CGFloat(count - 1)
            let radius = cell * (0.24 + 0.20 * depth)
            let color = mix(
                (0.12, 0.40, 0.20),
                (0.72, 0.93, 0.36),
                depth
            )
            let rect = CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(color))
            let highlight = CGRect(
                x: spot.x - radius * 0.55,
                y: spot.y - radius * 0.72,
                width: radius * 0.7,
                height: radius * 0.45
            )
            context.fill(Path(ellipseIn: highlight), with: .color(.white.opacity(0.18)))
            if index == 0 {
                drawEyes(at: spot, radius: radius, in: &context)
            }
        }
    }

    private func drawEyes(at spot: CGPoint, radius: CGFloat, in context: inout GraphicsContext) {
        let forward = vector(game.direction)
        let side = CGPoint(x: -forward.y, y: forward.x)
        let signs: [CGFloat] = [-1, 1]
        for sign in signs {
            let eye = CGPoint(
                x: spot.x + forward.x * radius * 0.28 + side.x * radius * 0.38 * sign,
                y: spot.y + forward.y * radius * 0.28 + side.y * radius * 0.38 * sign
            )
            let eyeRadius = radius * 0.28
            context.fill(
                Path(ellipseIn: CGRect(x: eye.x - eyeRadius, y: eye.y - eyeRadius, width: eyeRadius * 2, height: eyeRadius * 2)),
                with: .color(.white)
            )
            let pupilRadius = eyeRadius * 0.55
            let pupil = CGPoint(x: eye.x + forward.x * eyeRadius * 0.35, y: eye.y + forward.y * eyeRadius * 0.35)
            context.fill(
                Path(ellipseIn: CGRect(
                    x: pupil.x - pupilRadius,
                    y: pupil.y - pupilRadius,
                    width: pupilRadius * 2,
                    height: pupilRadius * 2
                )),
                with: .color(Color(red: 0.08, green: 0.14, blue: 0.08))
            )
        }
    }

    private func drawApple(at spot: CGPoint, cell: CGFloat, in context: inout GraphicsContext) {
        let radius = cell * 0.32
        let rect = CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.86, green: 0.16, blue: 0.16)))
        let shine = CGRect(x: spot.x - radius * 0.55, y: spot.y - radius * 0.7, width: radius * 0.45, height: radius * 0.32)
        context.fill(Path(ellipseIn: shine), with: .color(.white.opacity(0.45)))
        var leaf = Path()
        leaf.addEllipse(in: CGRect(x: spot.x - radius * 0.1, y: spot.y - radius * 1.25, width: radius * 0.7, height: radius * 0.38))
        context.fill(leaf, with: .color(Color(red: 0.35, green: 0.72, blue: 0.28)))
    }

    private func drawBonus(at spot: CGPoint, cell: CGFloat, in context: inout GraphicsContext) {
        let radius = cell * 0.30
        let rect = CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.98, green: 0.78, blue: 0.18)))
        let inner = radius * 0.45
        context.fill(
            Path(ellipseIn: CGRect(x: spot.x - inner, y: spot.y - inner, width: inner * 2, height: inner * 2)),
            with: .color(.white.opacity(0.85))
        )
    }

    private func drawRock(at spot: CGPoint, cell: CGFloat, in context: inout GraphicsContext) {
        let radius = cell * 0.30
        let rect = CGRect(x: spot.x - radius, y: spot.y - radius * 0.8, width: radius * 2, height: radius * 1.6)
        context.fill(
            Path(roundedRect: rect, cornerRadius: radius * 0.6),
            with: .color(Color(red: 0.28, green: 0.24, blue: 0.20))
        )
    }

    private func visualPoint(_ index: Int, origin: CGPoint, cell: CGFloat) -> CGPoint {
        let destination = game.snake[index]
        let source = sourcePoint(index)
        let from = center(source, origin: origin, cell: cell)
        let to = center(destination, origin: origin, cell: cell)
        return CGPoint(
            x: from.x + (to.x - from.x) * progress,
            y: from.y + (to.y - from.y) * progress
        )
    }

    private func sourcePoint(_ index: Int) -> SnakePoint {
        guard !previous.isEmpty else { return game.snake[index] }
        if previous.count == game.snake.count, previous.indices.contains(index) {
            return previous[index]
        }
        if index == 0 { return previous[0] }
        let behind = index - 1
        return previous.indices.contains(behind) ? previous[behind] : game.snake[index]
    }

    private func center(_ point: SnakePoint, origin: CGPoint, cell: CGFloat) -> CGPoint {
        CGPoint(
            x: origin.x + (CGFloat(point.column) + 0.5) * cell,
            y: origin.y + (CGFloat(point.row) + 0.5) * cell
        )
    }

    private func vector(_ direction: MoveDirection) -> CGPoint {
        switch direction {
        case .up: return CGPoint(x: 0, y: -1)
        case .down: return CGPoint(x: 0, y: 1)
        case .left: return CGPoint(x: -1, y: 0)
        case .right: return CGPoint(x: 1, y: 0)
        }
    }

    private func mix(_ tail: (CGFloat, CGFloat, CGFloat), _ head: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> Color {
        Color(
            red: tail.0 + (head.0 - tail.0) * t,
            green: tail.1 + (head.1 - tail.1) * t,
            blue: tail.2 + (head.2 - tail.2) * t
        )
    }
}

@MainActor
@Observable
final class SnakePlay {
    static let bestScoreKey = "bestScore"

    var match: SnakeMatch
    var previousSnake: [SnakePoint]
    var isRunning = false
    var didBeatRecord = false
    private var loop: Task<Void, Never>?
    private var wantsRun = false
    private var hurryDeadline: TimeInterval?
    private var stepStarted: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var interval: TimeInterval = SnakeGame.tickInterval(score: 0)

    private static func now() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    init() {
        let best = UserDefaults.standard.integer(forKey: Self.bestScoreKey)
        let opened = SnakeMatch(best: best)
        match = opened
        previousSnake = opened.game.snake
    }

    func progress(at date: Date) -> CGFloat {
        _ = date
        guard isRunning else { return 1 }
        let elapsed = Self.now() - stepStarted
        guard interval > 0 else { return 1 }
        return CGFloat(min(1, max(0, elapsed / interval)))
    }

    func resumeIfNeeded() {
        guard wantsRun, !match.game.isGameOver else { return }
        startLoop()
    }

    func suspend() {
        stopLoop()
    }

    func togglePause() {
        guard !match.game.isGameOver else { return }
        if wantsRun {
            wantsRun = false
            stopLoop()
        } else {
            wantsRun = true
            startLoop()
        }
    }

    func turn(_ direction: MoveDirection) {
        var next = match
        let accepted = next.game.setDirection(direction)
        match = next
        guard !match.game.isGameOver else { return }
        if !wantsRun || loop == nil {
            wantsRun = true
            startLoop()
            return
        }
        if accepted {
            let now = Self.now()
            let elapsed = now - stepStarted
            interval = SnakeGame.hurriedInterval(elapsed: elapsed, interval: interval)
            hurryDeadline = now + SnakeGame.hurryLead
            launchLoop()
        }
    }

    func restart() {
        wantsRun = false
        didBeatRecord = false
        stopLoop()
        var next = match
        next.restart()
        match = next
        previousSnake = match.game.snake
        stepStarted = Self.now()
    }

    private func startLoop() {
        guard loop == nil else { return }
        interval = SnakeGame.tickInterval(score: match.game.score)
        stepStarted = Self.now()
        isRunning = true
        // Starting a match still steps on the next slice.
        hurryDeadline = Self.now()
        launchLoop()
    }

    /// Sleeps until the next step or hurry deadline instead of polling at display rate.
    private func launchLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
            let delay = self.timeUntilNextStep()
            if delay > 0 {
                try? await Task.sleep(for: .seconds(min(delay, 60)), clock: .continuous)
                if Task.isCancelled { break }
            }
                self.tickIfDue()
            }
        }
    }

    private func timeUntilNextStep() -> TimeInterval {
        let now = Self.now()
        var target = stepStarted + interval
        if let hurryDeadline, hurryDeadline < target {
            target = hurryDeadline
        }
        return max(0, target - now)
    }

    /// A swipe finishes the current cell within a twentieth of a second.
    /// Starting a match still steps on the next slice.
    private func tickIfDue() {
        guard wantsRun, !match.game.isGameOver else { return }
        let now = Self.now()
        let elapsed = now - stepStarted
        let hurried = hurryDeadline.map { now >= $0 } ?? false
        guard hurried || elapsed >= interval else { return }
        hurryDeadline = nil
        tick()
    }

    private func stopLoop() {
        loop?.cancel()
        loop = nil
        hurryDeadline = nil
        isRunning = false
    }

    private func tick() {
        guard wantsRun, !match.game.isGameOver else { return }
        let beforeScore = match.game.score
        let beforeSnake = match.game.snake
        var next = match
        let moved = next.game.step()
        if moved {
            previousSnake = beforeSnake
        }
        let previousBest = next.best
        if moved {
            next.noteScore()
        }
        interval = SnakeGame.tickInterval(score: next.game.score)
        stepStarted = Self.now()
        match = next
        if next.best != previousBest {
            didBeatRecord = true
            UserDefaults.standard.set(next.best, forKey: Self.bestScoreKey)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if next.game.score > beforeScore {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        if next.game.isGameOver {
            wantsRun = false
            stopLoop()
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
