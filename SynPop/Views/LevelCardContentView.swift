import SwiftUI

struct LevelCardContentView: View {
    let level: GameLevel
    var appTheme: LevelTheme = LevelTheme.forEtap(0)
    let isUnlocked: Bool
    let isCompleted: Bool
    let isCurrentFrontier: Bool
    let stars: Int
    let accuracy: Int?
    let checkpoint: LevelCheckpoint?
    var isElevatedPreview: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private var accentTheme: LevelTheme {
        level.isDaily ? LevelTheme.daily : appTheme
    }

    var body: some View {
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
                        .foregroundStyle(accentTheme.primary)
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
                Text(checkpoint.resumeBadgeText)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(ForestColor.warning)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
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
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(cardFill)
                .shadow(
                    color: shadowColor,
                    radius: shadowRadius,
                    y: shadowYOffset
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(cardBorder, lineWidth: isCurrentFrontier || checkpoint != nil ? 1.6 : 1)
                }
        }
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
        return accentTheme.icon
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
        return accentTheme.primary
    }

    private var cardFill: Color {
        if !isUnlocked {
            return appTheme.surfaceMuted(for: colorScheme)
        }
        if isCurrentFrontier || checkpoint != nil || isElevatedPreview {
            return appTheme.surfaceElevated(for: colorScheme)
        }
        return appTheme.surface(for: colorScheme)
    }

    private var cardBorder: Color {
        if checkpoint != nil && isUnlocked {
            return ForestColor.warning.opacity(0.75)
        }
        if isCurrentFrontier {
            return accentTheme.primary.opacity(0.8)
        }
        if isCompleted {
            return ForestColor.success.opacity(0.42)
        }
        return appTheme.border(for: colorScheme)
    }

    private var shadowColor: Color {
        guard isUnlocked else { return .clear }
        if isElevatedPreview {
            return Color.black.opacity(colorScheme == .dark ? 0.44 : 0.18)
        }
        if isCurrentFrontier {
            return accentTheme.primary.opacity(colorScheme == .dark ? 0.22 : 0.14)
        }
        return Color.black.opacity(colorScheme == .dark ? 0.16 : 0.05)
    }

    private var shadowRadius: CGFloat {
        if isElevatedPreview {
            return 20
        }
        return isCurrentFrontier ? 8 : 3
    }

    private var shadowYOffset: CGFloat {
        if isElevatedPreview {
            return 10
        }
        return isCurrentFrontier ? 3 : 1
    }
}
