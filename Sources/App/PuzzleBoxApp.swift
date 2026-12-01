import SwiftUI

@main
struct PuzzleBoxApp: App {
    @State private var router = AppRouter()

    var body: some Scene {
        WindowGroup("Змейка") {
            RootView()
                .environment(router)
        }
    }
}
