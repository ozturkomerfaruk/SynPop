import SwiftUI

struct LevelMapView: View {
    let library: WordLibrary
    let progress: ProgressStore
    let isDarkMode: Bool
    let onToggleAppearance: () -> Void
    let onSelectLevel: (GameLevel) -> Void

    @State private var resetFeedbackTrigger = 0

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
        LevelTheme.forLevel(frontierLevelNumber)
    }

    private var maxPossibleStars: Int {
        library.levels.count * 3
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
                            .foregroundStyle(isDarkMode ? ForestColor.gold : ForestColor.primary)
                            .frame(width: 38, height: 38)
                            .background(ForestColor.surface, in: .circle)
                            .overlay {
                                Circle()
                                    .strokeBorder(ForestColor.border, lineWidth: 1)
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
                            .background(ForestColor.surface, in: .capsule)
                            .overlay {
                                Capsule()
                                    .strokeBorder(ForestColor.border, lineWidth: 1)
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
                            .background(ForestColor.surface, in: .capsule)
                            .overlay {
                                Capsule()
                                    .strokeBorder(ForestColor.border.opacity(0.8), lineWidth: 1)
                            }

                            HStack(spacing: 6) {
                                Image(systemName: "leaf.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(ForestColor.success)
                                Text("\(library.totalGroupCount) Kelime")
                                    .font(.system(.caption, design: .rounded, weight: .bold))
                                    .foregroundStyle(ForestColor.textSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(ForestColor.surface, in: .capsule)
                            .overlay {
                                Capsule()
                                    .strokeBorder(ForestColor.border.opacity(0.8), lineWidth: 1)
                            }

                            Spacer()
                        }
                    }
                    .padding(.top, 4)

                    LazyVGrid(columns: columns, spacing: 12) {
                        if let dailyLevel = library.dailyLevel {
                            let dailyCompleted = progress.isCompleted(levelNumber: dailyLevel.number)

                            LevelCardView(
                                level: dailyLevel,
                                isUnlocked: true,
                                isCompleted: dailyCompleted,
                                isCurrentFrontier: !dailyCompleted,
                                stars: progress.stars(for: dailyLevel.number),
                                accuracy: progress.accuracy(for: dailyLevel.number),
                                checkpoint: progress.checkpoint(for: dailyLevel.number),
                                onReset: {
                                    resetLevel(dailyLevel.number)
                                },
                                onTap: {
                                    onSelectLevel(dailyLevel)
                                }
                            )
                        }

                        ForEach(library.levels) { level in
                            let unlocked = progress.isUnlocked(levelNumber: level.number)
                            let completed = progress.isCompleted(levelNumber: level.number)
                            let isFrontier = level.number == frontierLevelNumber && !completed

                            LevelCardView(
                                level: level,
                                isUnlocked: unlocked,
                                isCompleted: completed,
                                isCurrentFrontier: isFrontier,
                                stars: progress.stars(for: level.number),
                                accuracy: progress.accuracy(for: level.number),
                                checkpoint: progress.checkpoint(for: level.number),
                                onReset: {
                                    resetLevel(level.number)
                                },
                                onTap: {
                                    onSelectLevel(level)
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
        }
        .sensoryFeedback(.warning, trigger: resetFeedbackTrigger)
    }

    private func resetLevel(_ levelNumber: Int) {
        withAnimation(.snappy(duration: 0.25)) {
            progress.resetLevel(levelNumber)
        }
        library.reshuffleLevels()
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
