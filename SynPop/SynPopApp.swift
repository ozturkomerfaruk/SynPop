import SwiftUI

@main
struct SynPopApp: App {
    @State private var library = WordLibrary(deferLoad: true)
    @State private var progress = ProgressStore(deferLoad: true)
    @State private var assistant = WordAssistantModel()
    @State private var speaker = WordSpeaker()
    @State private var appIconSync = AppIconSync()

    var body: some Scene {
        WindowGroup {
            ContentView(
                library: library,
                progress: progress,
                assistant: assistant,
                speaker: speaker,
                appIconSync: appIconSync
            )
        }
    }
}
