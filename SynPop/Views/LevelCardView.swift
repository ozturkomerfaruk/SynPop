import CoreGraphics
import SwiftUI

struct LevelCardView: View {
    let level: GameLevel
    let appTheme: LevelTheme
    let isUnlocked: Bool
    let isCompleted: Bool
    let isCurrentFrontier: Bool
    let stars: Int
    let accuracy: Int?
    let checkpoint: LevelCheckpoint?
    let isMenuOpen: Bool
    let isHiddenForMenu: Bool
    let onReset: () -> Void
    let onLongPress: (CGRect) -> Void
    let onTap: () -> Void

    init(
        level: GameLevel,
        appTheme: LevelTheme = LevelTheme.forEtap(0),
        isUnlocked: Bool,
        isCompleted: Bool,
        isCurrentFrontier: Bool,
        stars: Int,
        accuracy: Int?,
        checkpoint: LevelCheckpoint?,
        isMenuOpen: Bool = false,
        isHiddenForMenu: Bool = false,
        onReset: @escaping () -> Void = {},
        onLongPress: @escaping (CGRect) -> Void = { _ in },
        onTap: @escaping () -> Void
    ) {
        self.level = level
        self.appTheme = appTheme
        self.isUnlocked = isUnlocked
        self.isCompleted = isCompleted
        self.isCurrentFrontier = isCurrentFrontier
        self.stars = stars
        self.accuracy = accuracy
        self.checkpoint = checkpoint
        self.isMenuOpen = isMenuOpen
        self.isHiddenForMenu = isHiddenForMenu
        self.onReset = onReset
        self.onLongPress = onLongPress
        self.onTap = onTap
    }

    @State private var lockedShakeTrigger = 0
    @State private var cardSize: CGSize = .zero
    @State private var isLongPressActive = false
    @State private var isSuppressingTap = false
    @State private var tapSuppressionTask: Task<Void, Never>?

    var body: some View {
        Button(action: handleTap) {
            LevelCardContentView(
                level: level,
                appTheme: appTheme,
                isUnlocked: isUnlocked,
                isCompleted: isCompleted,
                isCurrentFrontier: isCurrentFrontier,
                stars: stars,
                accuracy: accuracy,
                checkpoint: checkpoint
            )
            .modifier(ShakeModifier(trigger: lockedShakeTrigger))
        }
        .buttonStyle(.plain)
        .opacity(isHiddenForMenu ? 0 : 1)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            if abs(newSize.width - cardSize.width) > 0.5 || abs(newSize.height - cardSize.height) > 0.5 {
                cardSize = newSize
            }
        }
        .gesture(
            CardLongPressGesture(
                isEnabled: isUnlocked,
                isMenuOpen: isMenuOpen,
                cardSize: cardSize,
                onLongPressBegan: handleLongPressBegan,
                onLongPressEnded: handleLongPressEnded
            )
        )
        .onDisappear {
            tapSuppressionTask?.cancel()
            tapSuppressionTask = nil
            isLongPressActive = false
            isSuppressingTap = false
        }
        .accessibilityLabel(accessibilityTitle)
        .accessibilityActions {
            if isUnlocked {
                Button("Resetle", action: onReset)
            }
        }
    }

    private var accessibilityTitle: String {
        if !isUnlocked {
            return "\(level.title), kilitli, \(level.groups.count) kelime"
        }
        if let checkpoint {
            return "\(level.title), kayıtlı, \(checkpoint.resumeAccessibilityText)"
        }
        if isCompleted {
            return "\(level.title), tamamlandı, \(stars) yıldız, \(level.groups.count) kelime"
        }
        return "\(level.title), \(level.groups.count) kelime, oyna"
    }

    private func handleTap() {
        guard !isLongPressActive, !isSuppressingTap, !isMenuOpen else { return }
        if isUnlocked {
            onTap()
        } else {
            lockedShakeTrigger += 1
        }
    }

    private func handleLongPressBegan(frame: CGRect) {
        guard isUnlocked else { return }
        tapSuppressionTask?.cancel()
        tapSuppressionTask = nil
        isLongPressActive = true
        isSuppressingTap = true
        onLongPress(frame)
    }

    private func handleLongPressEnded() {
        isLongPressActive = false
        tapSuppressionTask?.cancel()
        tapSuppressionTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            isSuppressingTap = false
        }
    }
}

#Preview("Gündüz") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 136), spacing: 12)], spacing: 12) {
            LevelCardView(
                level: GameLevel(
                    number: GameLevel.dailyNumber,
                    groups: [SynonymGroup(terms: [SynonymTerm(raw: "debunk"), SynonymTerm(raw: "refute"), SynonymTerm(raw: "disprove")])],
                    theme: .daily
                ),
                isUnlocked: true,
                isCompleted: false,
                isCurrentFrontier: true,
                stars: 0,
                accuracy: nil,
                checkpoint: nil
            ) {}

            LevelCardView(
                level: GameLevel(
                    number: 1,
                    groups: [SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")])],
                    theme: LevelTheme.forLevel(1)
                ),
                isUnlocked: true,
                isCompleted: true,
                isCurrentFrontier: false,
                stars: 3,
                accuracy: 98,
                checkpoint: nil
            ) {}

            LevelCardView(
                level: GameLevel(
                    number: 2,
                    groups: [SynonymGroup(terms: [SynonymTerm(raw: "passage (text)"), SynonymTerm(raw: "excerpt")])],
                    theme: LevelTheme.forLevel(2)
                ),
                isUnlocked: true,
                isCompleted: false,
                isCurrentFrontier: true,
                stars: 0,
                accuracy: nil,
                checkpoint: LevelCheckpoint(
                    levelNumber: 2,
                    roundGroupIDs: [["a"], ["b"], ["c"]],
                    completedEtapCount: 0,
                    completedSteps: 14,
                    mistakes: 1,
                    maxStreak: 9,
                    streak: 4,
                    resumeStage: .match,
                    resumeSubPhaseIndex: 1,
                    stageSubPhaseCount: 3
                )
            ) {}

            LevelCardView(
                level: GameLevel(
                    number: 3,
                    groups: [SynonymGroup(terms: [SynonymTerm(raw: "locate"), SynonymTerm(raw: "find (a place)")])],
                    theme: LevelTheme.forLevel(3)
                ),
                isUnlocked: false,
                isCompleted: false,
                isCurrentFrontier: false,
                stars: 0,
                accuracy: nil,
                checkpoint: nil
            ) {}
        }
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 136), spacing: 12)], spacing: 12) {
            LevelCardView(
                level: GameLevel(
                    number: GameLevel.dailyNumber,
                    groups: [SynonymGroup(terms: [SynonymTerm(raw: "debunk"), SynonymTerm(raw: "refute"), SynonymTerm(raw: "disprove")])],
                    theme: .daily
                ),
                isUnlocked: true,
                isCompleted: false,
                isCurrentFrontier: true,
                stars: 0,
                accuracy: nil,
                checkpoint: nil
            ) {}

            LevelCardView(
                level: GameLevel(
                    number: 1,
                    groups: [SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")])],
                    theme: LevelTheme.forLevel(1)
                ),
                isUnlocked: true,
                isCompleted: true,
                isCurrentFrontier: false,
                stars: 3,
                accuracy: 98,
                checkpoint: nil
            ) {}
        }
        .padding()
    }
    .preferredColorScheme(.dark)
}
