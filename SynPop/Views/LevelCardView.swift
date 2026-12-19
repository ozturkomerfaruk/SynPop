import SwiftUI

struct LevelCardView: View {
    let level: GameLevel
    let isUnlocked: Bool
    let isCompleted: Bool
    let isCurrentFrontier: Bool
    let stars: Int
    let accuracy: Int?
    let checkpoint: LevelCheckpoint?
    let onReset: () -> Void
    let onTap: () -> Void

    init(
        level: GameLevel,
        isUnlocked: Bool,
        isCompleted: Bool,
        isCurrentFrontier: Bool,
        stars: Int,
        accuracy: Int?,
        checkpoint: LevelCheckpoint?,
        onReset: @escaping () -> Void = {},
        onTap: @escaping () -> Void
    ) {
        self.level = level
        self.isUnlocked = isUnlocked
        self.isCompleted = isCompleted
        self.isCurrentFrontier = isCurrentFrontier
        self.stars = stars
        self.accuracy = accuracy
        self.checkpoint = checkpoint
        self.onReset = onReset
        self.onTap = onTap
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var lockedShakeTrigger = 0

    var body: some View {
        Button(action: handleTap) {
            VStack(spacing: 7) {
                HStack(spacing: 4) {
                    Image(systemName: statusIcon)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(statusIconColor)

                    if checkpoint != nil && isUnlocked {
                        Text("DEVAM")
                            .font(.system(size: 10.5, weight: .black, design: .rounded))
                            .foregroundStyle(ForestColor.warning)
                    } else if isCompleted, let accuracy {
                        Text("%\(accuracy)")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ForestColor.success)
                            .monospacedDigit()
                    } else if isCurrentFrontier {
                        Text("OYNA")
                            .font(.system(size: 10.5, weight: .black, design: .rounded))
                            .foregroundStyle(level.theme.primary)
                    }
                }
                .frame(height: 16)

                ZStack {
                    Text("0")
                        .font(.system(size: 31, weight: .black, design: .rounded))
                        .hidden()
                        .accessibilityHidden(true)

                    if level.isDaily {
                        Text(level.title)
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundStyle(ForestColor.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    } else {
                        Text("\(level.number)")
                            .font(.system(size: 31, weight: .black, design: .rounded))
                            .foregroundStyle(isUnlocked ? ForestColor.textPrimary : ForestColor.textMuted)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }

                if let checkpoint, isUnlocked {
                    Text("Etap \(checkpoint.nextEtapNumber)/\(checkpoint.totalEtapCount)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(ForestColor.warning)
                        .monospacedDigit()
                        .lineLimit(1)
                } else if isCompleted {
                    HStack(spacing: 3) {
                        ForEach(1...3, id: \.self) { index in
                            Image(systemName: index <= stars ? "star.fill" : "star")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(
                                    index <= stars
                                        ? ForestColor.gold
                                        : ForestColor.textMuted.opacity(0.45)
                                )
                        }
                    }
                } else {
                    Text("\(level.groups.count) kelime")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(isUnlocked ? ForestColor.textSecondary : ForestColor.textMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.vertical, 15)
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .fill(cardFill)
                    .shadow(
                        color: shadowColor,
                        radius: isCurrentFrontier ? 8 : 3,
                        y: isCurrentFrontier ? 3 : 1
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(cardBorder, lineWidth: isCurrentFrontier || checkpoint != nil ? 1.6 : 1)
                    }
            }
            .modifier(ShakeModifier(trigger: lockedShakeTrigger))
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18))
        .contextMenu {
            if isUnlocked {
                Button("Resetle", systemImage: "arrow.counterclockwise", role: .destructive, action: onReset)
            }
        }
        .accessibilityLabel(accessibilityTitle)
    }

    private var statusIcon: String {
        if !isUnlocked {
            return "lock.fill"
        }
        if checkpoint != nil {
            return "bookmark.fill"
        }
        if isCompleted {
            return "checkmark.circle.fill"
        }
        return level.theme.icon
    }

    private var statusIconColor: Color {
        if !isUnlocked {
            return ForestColor.textMuted
        }
        if checkpoint != nil {
            return ForestColor.warning
        }
        if isCompleted {
            return ForestColor.success
        }
        return level.theme.primary
    }

    private var cardFill: Color {
        if !isUnlocked {
            return ForestColor.surfaceMuted
        }
        if isCurrentFrontier || checkpoint != nil {
            return ForestColor.surfaceElevated
        }
        return ForestColor.surface
    }

    private var cardBorder: Color {
        if checkpoint != nil && isUnlocked {
            return ForestColor.warning.opacity(0.75)
        }
        if isCurrentFrontier {
            return level.theme.primary.opacity(0.8)
        }
        if isCompleted {
            return ForestColor.success.opacity(0.42)
        }
        return ForestColor.border
    }

    private var shadowColor: Color {
        guard isUnlocked else { return .clear }
        if isCurrentFrontier {
            return level.theme.primary.opacity(colorScheme == .dark ? 0.22 : 0.14)
        }
        return Color.black.opacity(colorScheme == .dark ? 0.16 : 0.05)
    }

    private var accessibilityTitle: String {
        if !isUnlocked {
            return "\(level.title), kilitli, \(level.groups.count) kelime"
        }
        if let checkpoint {
            return "\(level.title), kayıtlı, Etap \(checkpoint.nextEtapNumber)/\(checkpoint.totalEtapCount) devam et"
        }
        if isCompleted {
            return "\(level.title), tamamlandı, \(stars) yıldız, \(level.groups.count) kelime"
        }
        return "\(level.title), \(level.groups.count) kelime, oyna"
    }

    private func handleTap() {
        if isUnlocked {
            onTap()
        } else {
            lockedShakeTrigger += 1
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
                    completedEtapCount: 1,
                    levelMistakeGroupIDs: [],
                    completedSteps: 40,
                    mistakes: 2,
                    maxStreak: 9,
                    streak: 4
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
