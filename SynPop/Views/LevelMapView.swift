import CoreGraphics
import SwiftUI

struct LevelMapView: View {
    let library: WordLibrary
    let progress: ProgressStore
    let isDarkMode: Bool
    let onToggleAppearance: () -> Void
    let onSelectLevel: (GameLevel) -> Void
    var onSelectEtap: (GameLevel, Int) -> Void = { _, _ in }

    @Environment(\.colorScheme) private var colorScheme
    @State private var resetFeedbackTrigger = 0
    @State private var menuOpenFeedbackTrigger = 0
    @State private var activeResetMenu: LevelResetMenuTarget?
    @State private var containerGlobalFrame: CGRect = .zero

    private let columns = [
        GridItem(.adaptive(minimum: 104, maximum: 136), spacing: 12)
    ]

    private var frontierLevelNumber: Int {
        for level in library.levels {
            if progress.isUnlocked(levelNumber: level.number) && !progress.isCompleted(levelNumber: level.number) {
                return level.number
            }
        }
        return library.levels.last?.number ?? 1
    }

    private var activeTheme: LevelTheme {
        progress.activeTheme
    }

    private var maxPossibleStars: Int {
        library.levels.count * 3
    }

    private var isResetMenuOpen: Bool {
        activeResetMenu != nil
    }

    var body: some View {
        ZStack {
            SynPopBackground(theme: activeTheme)

            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 10) {
                        HStack(alignment: .center, spacing: 8) {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 13)
                                        .fill(activeTheme.gradient)
                                        .frame(width: 42, height: 42)
                                        .shadow(color: activeTheme.primary.opacity(0.24), radius: 8, y: 3)

                                    Image(systemName: "leaf.fill")
                                        .font(.system(size: 19, weight: .bold))
                                        .foregroundStyle(.white)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text("SynPop")
                                        .font(.system(size: 28, weight: .black, design: .rounded))
                                        .foregroundStyle(ForestColor.textPrimary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)

                                    Text("EŞ ANLAM ORMANI")
                                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                        .tracking(1.2)
                                        .foregroundStyle(ForestColor.textSecondary)
                                }
                            }

                            Spacer()

                            Button(
                                isDarkMode ? "Gündüz moduna geç" : "Gece moduna geç",
                                systemImage: isDarkMode ? "sun.max.fill" : "moon.fill",
                                action: onToggleAppearance
                            )
                            .labelStyle(.iconOnly)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(isDarkMode ? ForestColor.gold : activeTheme.primary)
                            .frame(width: 38, height: 38)
                            .background(activeTheme.surface(for: colorScheme), in: .circle)
                            .overlay {
                                Circle()
                                    .strokeBorder(activeTheme.border(for: colorScheme), lineWidth: 1)
                            }
                            .buttonStyle(.plain)

                            HStack(spacing: 5) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(ForestColor.gold)
                                Text("\(progress.totalStars(for: library.levels))/\(maxPossibleStars)")
                                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                                    .foregroundStyle(ForestColor.textPrimary)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(activeTheme.surface(for: colorScheme), in: .capsule)
                            .overlay {
                                Capsule()
                                    .strokeBorder(activeTheme.border(for: colorScheme), lineWidth: 1)
                            }
                        }

                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "flag.checkered")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(activeTheme.primary)
                                Text("\(progress.completedCount(for: library.levels))/\(library.levels.count) Bölüm")
                                    .font(.system(.caption, design: .rounded, weight: .bold))
                                    .foregroundStyle(ForestColor.textSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(activeTheme.surface(for: colorScheme), in: .capsule)
                            .overlay {
                                Capsule()
                                    .strokeBorder(activeTheme.border(for: colorScheme), lineWidth: 1)
                            }

                            HStack(spacing: 6) {
                                Image(systemName: "leaf.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(activeTheme.primary)
                                Text("\(library.totalGroupCount) Kelime")
                                    .font(.system(.caption, design: .rounded, weight: .bold))
                                    .foregroundStyle(ForestColor.textSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(activeTheme.surface(for: colorScheme), in: .capsule)
                            .overlay {
                                Capsule()
                                    .strokeBorder(activeTheme.border(for: colorScheme), lineWidth: 1)
                            }

                            Spacer()
                        }
                    }
                    .padding(.top, 4)

                    LazyVGrid(columns: columns, spacing: 12) {
                        if let dailyLevel = library.dailyLevel {
                            let dailyCompleted = progress.isCompleted(levelNumber: dailyLevel.number)
                            let dailyStars = progress.stars(for: dailyLevel.number)
                            let dailyAccuracy = progress.accuracy(for: dailyLevel.number)
                            let dailyCheckpoint = progress.checkpoint(for: dailyLevel.number)

                            LevelCardView(
                                level: dailyLevel,
                                appTheme: activeTheme,
                                isUnlocked: true,
                                isCompleted: dailyCompleted,
                                isCurrentFrontier: !dailyCompleted,
                                stars: dailyStars,
                                accuracy: dailyAccuracy,
                                checkpoint: dailyCheckpoint,
                                isMenuOpen: isResetMenuOpen,
                                isHiddenForMenu: activeResetMenu?.level.number == dailyLevel.number,
                                onReset: {
                                    resetLevel(dailyLevel.number)
                                },
                                onLongPress: { globalFrame in
                                    presentResetMenu(
                                        for: dailyLevel,
                                        isCompleted: dailyCompleted,
                                        isCurrentFrontier: !dailyCompleted,
                                        stars: dailyStars,
                                        accuracy: dailyAccuracy,
                                        checkpoint: dailyCheckpoint,
                                        cardGlobalFrame: globalFrame
                                    )
                                },
                                onTap: {
                                    openLevelIfAllowed(dailyLevel)
                                }
                            )
                        }

                        ForEach(library.levels) { level in
                            let unlocked = progress.isUnlocked(levelNumber: level.number)
                            let completed = progress.isCompleted(levelNumber: level.number)
                            let isFrontier = level.number == frontierLevelNumber && !completed
                            let stars = progress.stars(for: level.number)
                            let accuracy = progress.accuracy(for: level.number)
                            let checkpoint = progress.checkpoint(for: level.number)

                            LevelCardView(
                                level: level,
                                appTheme: activeTheme,
                                isUnlocked: unlocked,
                                isCompleted: completed,
                                isCurrentFrontier: isFrontier,
                                stars: stars,
                                accuracy: accuracy,
                                checkpoint: checkpoint,
                                isMenuOpen: isResetMenuOpen,
                                isHiddenForMenu: activeResetMenu?.level.number == level.number,
                                onReset: {
                                    resetLevel(level.number)
                                },
                                onLongPress: { globalFrame in
                                    presentResetMenu(
                                        for: level,
                                        isCompleted: completed,
                                        isCurrentFrontier: isFrontier,
                                        stars: stars,
                                        accuracy: accuracy,
                                        checkpoint: checkpoint,
                                        cardGlobalFrame: globalFrame
                                    )
                                },
                                onTap: {
                                    openLevelIfAllowed(level)
                                }
                            )
                        }
                    }
                    .padding(.bottom, 20)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(isResetMenuOpen)
            .allowsHitTesting(!isResetMenuOpen)
            .accessibilityHidden(isResetMenuOpen)

            if let menuTarget = activeResetMenu {
                LevelResetMenuOverlay(
                    target: menuTarget,
                    appTheme: activeTheme,
                    containerSize: containerGlobalFrame.size,
                    onSelectEtap: { etapIndex in
                        commitSelectEtap(etapIndex, for: menuTarget.level)
                    },
                    onResetCurrentEtap: {
                        commitResetCurrentEtap(for: menuTarget.level.number)
                    },
                    onReset: {
                        commitReset(for: menuTarget.level.number)
                    },
                    onDismiss: dismissResetMenu
                )
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { newFrame in
            let sizeChanged = abs(newFrame.width - containerGlobalFrame.width) > 4
                || abs(newFrame.height - containerGlobalFrame.height) > 4
            let originChanged = abs(newFrame.minX - containerGlobalFrame.minX) > 1
                || abs(newFrame.minY - containerGlobalFrame.minY) > 1
            if sizeChanged || originChanged {
                containerGlobalFrame = newFrame
                if sizeChanged, activeResetMenu != nil {
                    activeResetMenu = nil
                }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: menuOpenFeedbackTrigger)
        .sensoryFeedback(.warning, trigger: resetFeedbackTrigger)
    }

    private func openLevelIfAllowed(_ level: GameLevel) {
        guard activeResetMenu == nil else { return }
        onSelectLevel(level)
    }

    private func presentResetMenu(
        for level: GameLevel,
        isCompleted: Bool,
        isCurrentFrontier: Bool,
        stars: Int,
        accuracy: Int?,
        checkpoint: LevelCheckpoint?,
        cardGlobalFrame: CGRect
    ) {
        guard activeResetMenu == nil,
              progress.isUnlocked(levelNumber: level.number),
              containerGlobalFrame.width > 0,
              containerGlobalFrame.height > 0 else {
            return
        }

        let localFrame = CGRect(
            x: cardGlobalFrame.minX - containerGlobalFrame.minX,
            y: cardGlobalFrame.minY - containerGlobalFrame.minY,
            width: cardGlobalFrame.width,
            height: cardGlobalFrame.height
        )

        activeResetMenu = LevelResetMenuTarget(
            level: level,
            isCompleted: isCompleted,
            isCurrentFrontier: isCurrentFrontier,
            stars: stars,
            accuracy: accuracy,
            checkpoint: checkpoint,
            cardFrame: localFrame
        )
        menuOpenFeedbackTrigger += 1
    }

    private func commitSelectEtap(_ etapIndex: Int, for level: GameLevel) {
        activeResetMenu = nil
        onSelectEtap(level, etapIndex)
    }

    private func commitResetCurrentEtap(for levelNumber: Int) {
        activeResetMenu = nil
        withAnimation(.snappy(duration: 0.25)) {
            progress.resetCurrentEtap(for: levelNumber)
        }
        resetFeedbackTrigger += 1
    }

    private func commitReset(for levelNumber: Int) {
        activeResetMenu = nil
        resetLevel(levelNumber)
    }

    private func dismissResetMenu() {
        activeResetMenu = nil
    }

    private func resetLevel(_ levelNumber: Int) {
        withAnimation(.snappy(duration: 0.25)) {
            progress.resetLevel(levelNumber)
        }
        resetFeedbackTrigger += 1
    }
}

#Preview("Gündüz") {
    let sampleGroups = (1...240).map { index in
        SynonymGroup(terms: [SynonymTerm(raw: "word\(index)a"), SynonymTerm(raw: "word\(index)b")])
    }
    LevelMapView(
        library: WordLibrary(groups: sampleGroups, dailyGroups: Array(sampleGroups.prefix(28))),
        progress: ProgressStore(previewRecords: [1: LevelRecord(isCompleted: true, bestStars: 3, bestAccuracy: 96)]),
        isDarkMode: false,
        onToggleAppearance: {}
    ) { _ in }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let sampleGroups = (1...240).map { index in
        SynonymGroup(terms: [SynonymTerm(raw: "word\(index)a"), SynonymTerm(raw: "word\(index)b")])
    }
    LevelMapView(
        library: WordLibrary(groups: sampleGroups, dailyGroups: Array(sampleGroups.prefix(28))),
        progress: ProgressStore(previewRecords: [1: LevelRecord(isCompleted: true, bestStars: 3, bestAccuracy: 96)]),
        isDarkMode: true,
        onToggleAppearance: {}
    ) { _ in }
    .preferredColorScheme(.dark)
}
