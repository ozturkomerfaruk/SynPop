import SwiftUI

struct ContentView: View {
    let library: WordLibrary
    let progress: ProgressStore

    @AppStorage("SynPop.AppAppearance") private var appearanceRawValue = AppAppearance.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var navigationPath: [ActiveLevelSession] = []
    @State private var assistant = WordAssistantModel()
    @State private var assistantContext: AssistantContext?
    @State private var reshuffleTask: Task<Void, Never>?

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
                    onSelectNextLevel: openLevel,
                    onReplay: { replayLevel(numbered: session.level.number) },
                    onOpenAssistant: openAssistant,
                    onClose: closeLevel
                )
                .id(session.id)
                .toolbarVisibility(.hidden, for: .navigationBar)
            }
        }
        .preferredColorScheme(appearance.colorScheme)
        .sheet(item: $assistantContext) { context in
            WordAssistantView(
                assistant: assistant,
                context: context
            )
            .preferredColorScheme(appearance.colorScheme)
        }
        .task(id: library.dailyDeckSignature) {
            progress.syncDailyDeck(signature: library.dailyDeckSignature)
        }
        .onChange(of: navigationPath.isEmpty) { _, isEmpty in
            reshuffleTask?.cancel()
            guard isEmpty else { return }
            reshuffleTask = Task {
                try? await Task.sleep(for: .milliseconds(380))
                guard !Task.isCancelled, navigationPath.isEmpty else { return }
                library.reshuffleLevels()
            }
        }
    }

    private func openAssistant(_ context: AssistantContext) {
        assistantContext = context
    }

    private func toggleAppearance() {
        let next: AppAppearance = isDarkMode ? .light : .dark
        appearanceRawValue = next.rawValue
    }

    private func openLevel(_ level: GameLevel) {
        guard progress.isUnlocked(levelNumber: level.number) else { return }
        reshuffleTask?.cancel()

        let session: ActiveLevelSession
        if let savedCheckpoint = progress.checkpoint(for: level.number) {
            if let restoredLevel = library.level(from: savedCheckpoint) {
                session = ActiveLevelSession(level: restoredLevel, checkpoint: savedCheckpoint)
            } else {
                progress.clearCheckpoint(for: level.number)
                let excluded = progress.activeCheckpointGroupIDs(excludingLevel: level.number)
                let freshLevel = library.randomizedLevel(for: level.number, excluding: excluded) ?? level
                session = ActiveLevelSession(level: freshLevel, checkpoint: nil)
            }
        } else {
            let excluded = progress.activeCheckpointGroupIDs(excludingLevel: level.number)
            let freshLevel = library.randomizedLevel(for: level.number, excluding: excluded) ?? level
            session = ActiveLevelSession(level: freshLevel, checkpoint: nil)
        }

        navigationPath = [session]
    }

    private func replayLevel(numbered levelNumber: Int) {
        guard progress.isUnlocked(levelNumber: levelNumber) else { return }
        reshuffleTask?.cancel()
        progress.clearCheckpoint(for: levelNumber)
        let excluded = progress.activeCheckpointGroupIDs(excludingLevel: levelNumber)
        guard let freshLevel = library.randomizedLevel(for: levelNumber, excluding: excluded) else { return }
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
