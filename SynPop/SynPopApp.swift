import SwiftUI

@main
struct SynPopApp: App {
    @State private var library = WordLibrary()
    @State private var progress = ProgressStore()

    var body: some Scene {
        WindowGroup {
            ContentView(library: library, progress: progress)
        }
    }
}
