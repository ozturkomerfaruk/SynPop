import SwiftUI

struct ContentView: View {
    let library: WordLibrary
    let progress: ProgressStore

    @AppStorage("SynPop.AppAppearance") private var appearanceRawValue = AppAppearance.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var navigationPath: [ActiveLevelSession] = []
    @State private var assistant = WordAssistantModel()

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRawValue) ?? .system
    }

    private var isDarkMode: Bool {
        switch appearance {
        case .system: systemColorScheme == .dark
        case .light: false
        case .dark: true
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            LevelMapView(
                library: library,
                progress: progress,
                isDarkMode: isDarkMode,
                onToggleAppearance: toggleAppearance,
                onSelectLevel: openLevel
            )
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: ActiveLevelSession.self) { session in
                LevelPlayView(
                    level: session.level,
                    checkpoint: session.checkpoint,
                    library: library,
                    progress: progress,
                    assistant: assistant,
                    onSelectNextLevel: openLevel,
                    onReplay: { replayLevel(numbered: session.level.number) },
                    onClose: closeLevel
                )
                .id(session.id)
                .toolbarVisibility(.hidden, for: .navigationBar)
            }
        }
        .preferredColorScheme(appearance.colorScheme)
        .task(id: library.dailyDeckSignature) {
            progress.syncDailyDeck(signature: library.dailyDeckSignature)
        }
        .onChange(of: navigationPath.isEmpty) { _, isEmpty in
            guard isEmpty else { return }
            assistant.clearMessages(resettingContext: true)
        }
    }

    private func toggleAppearance() {
        let next: AppAppearance = isDarkMode ? .light : .dark
        appearanceRawValue = next.rawValue
    }

    private func openLevel(_ level: GameLevel) {
        guard progress.isUnlocked(levelNumber: level.number) else { return }
        assistant.clearMessages(resettingContext: true)

        let session: ActiveLevelSession
        if let savedCheckpoint = progress.checkpoint(for: level.number) {
            if let restoredLevel = library.level(from: savedCheckpoint) {
                session = ActiveLevelSession(level: restoredLevel, checkpoint: savedCheckpoint)
            } else {
                progress.clearCheckpoint(for: level.number)
                let freshLevel = library.level(numbered: level.number) ?? level
                session = ActiveLevelSession(level: freshLevel, checkpoint: nil)
            }
        } else {
            let freshLevel = library.level(numbered: level.number) ?? level
            session = ActiveLevelSession(level: freshLevel, checkpoint: nil)
        }

        navigationPath = [session]
    }

    private func replayLevel(numbered levelNumber: Int) {
        guard progress.isUnlocked(levelNumber: levelNumber) else { return }
        assistant.clearMessages(resettingContext: true)
        progress.clearCheckpoint(for: levelNumber)
        guard let freshLevel = library.level(numbered: levelNumber) else { return }
        navigationPath = [ActiveLevelSession(level: freshLevel, checkpoint: nil)]
    }

    private func closeLevel() {
        navigationPath.removeAll()
    }
}

#Preview("Gündüz") {
    let groups = [
        SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")]),
        SynonymGroup(terms: [SynonymTerm(raw: "overwhelming"), SynonymTerm(raw: "intense")]),
        SynonymGroup(terms: [SynonymTerm(raw: "demanding"), SynonymTerm(raw: "challenging")]),
    ]
    ContentView(
        library: WordLibrary(groups: groups, dailyGroups: Array(groups.prefix(2))),
        progress: ProgressStore(previewRecords: [:])
    )
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let groups = [
        SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")]),
        SynonymGroup(terms: [SynonymTerm(raw: "overwhelming"), SynonymTerm(raw: "intense")]),
        SynonymGroup(terms: [SynonymTerm(raw: "demanding"), SynonymTerm(raw: "challenging")]),
    ]
    ContentView(
        library: WordLibrary(groups: groups, dailyGroups: Array(groups.prefix(2))),
        progress: ProgressStore(previewRecords: [:])
    )
    .preferredColorScheme(.dark)
}
