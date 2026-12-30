import SwiftUI

struct ContentView: View {
    private enum StartupTaskKind: Sendable {
        case libraryAndProgress
        case assistant
        case speaker
    }

    let library: WordLibrary
    let progress: ProgressStore
    let assistant: WordAssistantModel
    let speaker: WordSpeaker
    let appIconSync: AppIconSync

    @AppStorage("SynPop.AppAppearance") private var appearanceRawValue = AppAppearance.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @State private var navigationPath: [ActiveLevelSession] = []
    @State private var isLaunchReady: Bool
    @State private var launchProgress: Double = 0.12
    @State private var launchStatusText = "Hazırlanıyor..."

    private let minimumSplashMilliseconds = 550

    init(
        library: WordLibrary,
        progress: ProgressStore,
        assistant: WordAssistantModel? = nil,
        speaker: WordSpeaker? = nil,
        appIconSync: AppIconSync? = nil,
        skipSplash: Bool = false
    ) {
        self.library = library
        self.progress = progress
        self.assistant = assistant ?? WordAssistantModel()
        self.speaker = speaker ?? WordSpeaker()
        self.appIconSync = appIconSync ?? AppIconSync()
        _isLaunchReady = State(initialValue: skipSplash)
    }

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
        ZStack {
            if isLaunchReady {
                NavigationStack(path: $navigationPath) {
                    LevelMapView(
                        library: library,
                        progress: progress,
                        isDarkMode: isDarkMode,
                        onToggleAppearance: toggleAppearance,
                        onSelectLevel: openLevel,
                        onSelectEtap: openLevelAtEtap
                    )
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    .navigationDestination(for: ActiveLevelSession.self) { session in
                        LevelPlayView(
                            level: session.level,
                            checkpoint: session.checkpoint,
                            library: library,
                            progress: progress,
                            assistant: assistant,
                            speaker: speaker,
                            onSelectNextLevel: openLevel,
                            onReplay: { replayLevel(numbered: session.level.number) },
                            onClose: closeLevel
                        )
                        .id(session.id)
                        .toolbarVisibility(.hidden, for: .navigationBar)
                    }
                }
                .transition(.opacity)
            } else {
                SplashView(
                    progress: launchProgress,
                    statusText: launchStatusText,
                    theme: progress.activeTheme
                )
                .transition(.opacity)
            }
        }
        .preferredColorScheme(appearance.colorScheme)
        .task {
            await runAppBootstrap()
        }
        .onChange(of: navigationPath.isEmpty) { _, isEmpty in
            guard isEmpty else { return }
            assistant.clearMessages(resettingContext: true)
        }
        .onChange(of: progress.activeThemeIndex) { _, _ in
            guard isLaunchReady else { return }
            appIconSync.sync(to: progress.activeTheme)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                if isLaunchReady {
                    appIconSync.syncPendingIfNeeded()
                }
            } else {
                speaker.stop()
            }
        }
    }

    private func runAppBootstrap() async {
        guard !isLaunchReady else { return }

        let clock = ContinuousClock()
        let launchStart = clock.now
        let minimumDuration: Duration = reduceMotion ? .zero : .milliseconds(minimumSplashMilliseconds)
        let shouldWarmSpeaker = !isVoiceOverEnabled

        launchStatusText = "Hazırlanıyor..."
        launchProgress = 0.12
        CardLongPressGesture.warmUpHaptics()

        let library = self.library
        let progress = self.progress
        let assistant = self.assistant
        let speaker = self.speaker

        await withTaskGroup(of: StartupTaskKind.self) { group in
            group.addTask {
                await Self.runLibraryAndProgressBootstrap(library: library, progress: progress)
            }

            group.addTask {
                await assistant.prepareSession()
                return .assistant
            }

            group.addTask {
                if shouldWarmSpeaker {
                    await speaker.warmUp()
                }
                return .speaker
            }

            var completedWeight = 0.12
            for await completed in group {
                switch completed {
                case .libraryAndProgress:
                    completedWeight += 0.28
                    if completedWeight < 0.99 {
                        launchStatusText = "Neredeyse hazır..."
                    }
                case .assistant:
                    completedWeight += 0.25
                case .speaker:
                    completedWeight += 0.35
                }
                launchProgress = min(1.0, completedWeight)
            }
        }

        launchProgress = 1.0
        launchStatusText = "Hazır!"

        let elapsed = clock.now - launchStart
        if elapsed < minimumDuration {
            try? await Task.sleep(for: minimumDuration - elapsed)
        }
        guard !Task.isCancelled else { return }

        if reduceMotion {
            isLaunchReady = true
        } else {
            withAnimation(.easeOut(duration: 0.30)) {
                isLaunchReady = true
            }
        }
        appIconSync.sync(to: progress.activeTheme)
    }

    private static func runLibraryAndProgressBootstrap(
        library: WordLibrary,
        progress: ProgressStore
    ) async -> StartupTaskKind {
        async let loadLibrary: Void = library.loadBundleIfNeeded()
        async let loadProgress: Void = progress.loadIfNeeded()
        _ = await (loadLibrary, loadProgress)
        progress.syncDailyDeck(signature: library.dailyDeckSignature)
        if let dailyCheckpoint = progress.checkpoint(for: GameLevel.dailyNumber),
           library.resolveRounds(from: dailyCheckpoint) == nil {
            progress.clearCheckpoint(for: GameLevel.dailyNumber)
        }
        return .libraryAndProgress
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

    private func openLevelAtEtap(_ level: GameLevel, etapIndex: Int) {
        guard progress.isUnlocked(levelNumber: level.number) else { return }
        assistant.clearMessages(resettingContext: true)

        let freshLevel = library.level(numbered: level.number) ?? level
        let existingCheckpoint = progress.checkpoint(for: level.number)
        let isCompleted = progress.isCompleted(levelNumber: level.number)

        if let etapCheckpoint = LevelCheckpoint.startingAtEtap(
            index: etapIndex,
            for: freshLevel,
            existingCheckpoint: existingCheckpoint,
            isLevelCompleted: isCompleted
        ) {
            if etapCheckpoint.hasProgress {
                progress.saveCheckpoint(etapCheckpoint)
                navigationPath = [ActiveLevelSession(level: freshLevel, checkpoint: etapCheckpoint)]
            } else {
                progress.clearCheckpoint(for: level.number)
                navigationPath = [ActiveLevelSession(level: freshLevel, checkpoint: nil)]
            }
            return
        }

        openLevel(freshLevel)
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
        progress: ProgressStore(previewRecords: [:]),
        assistant: WordAssistantModel(previewMessages: []),
        appIconSync: AppIconSync(isEnabled: false),
        skipSplash: true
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
        progress: ProgressStore(previewRecords: [:]),
        assistant: WordAssistantModel(previewMessages: []),
        appIconSync: AppIconSync(isEnabled: false),
        skipSplash: true
    )
    .preferredColorScheme(.dark)
}
