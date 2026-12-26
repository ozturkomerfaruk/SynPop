import SwiftUI

struct LevelVictoryView: View {
    let level: GameLevel
    var theme: LevelTheme = LevelTheme.forEtap(0)
    let stars: Int
    let accuracy: Int
    let maxStreak: Int
    let mistakes: Int
    var knownGroupCount: Int? = nil
    var practicedGroupCount: Int? = nil
    let nextLevelTitle: String?
    let onNextLevel: (() -> Void)?
    let onReplay: () -> Void
    let onBackToMap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var revealedStars = 0

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                ForEach(1...3, id: \.self) { index in
                    let earned = index <= stars
                    let visible = index <= revealedStars
                    Image(systemName: earned ? "star.fill" : "star")
                        .font(.system(size: index == 2 ? 48 : 38, weight: .bold))
                        .foregroundStyle(earned ? ForestColor.gold : ForestColor.textMuted.opacity(0.35))
                        .scaleEffect(visible ? 1 : 0.25)
                        .opacity(visible ? 1 : 0)
                        .offset(y: index == 2 ? -8 : 0)
                        .animation(.spring(response: 0.42, dampingFraction: 0.6), value: revealedStars)
                }
            }
            .padding(.top, 4)

            VStack(spacing: 8) {
                Text(level.isDaily ? "Günlük Çalışma Tamamlandı!" : "\(level.title) Tamamlandı!")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(ForestColor.textPrimary)
                    .multilineTextAlignment(.center)

                if let nextLevelTitle {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.open.fill")
                        Text("\(nextLevelTitle) Açıldı")
                    }
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(ForestColor.success)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(ForestColor.successSurface, in: .capsule)
                } else {
                    Text(level.isDaily ? "Bugünkü kelimeleri başarıyla pekiştirdin!" : "Tüm bölümleri tamamladın!")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(ForestColor.textSecondary)
                }

                if let knownGroupCount,
                   let practicedGroupCount,
                   knownGroupCount + practicedGroupCount > 0 {
                    let totalGroups = knownGroupCount + practicedGroupCount
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.stack.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.primary)
                        Text(
                            practicedGroupCount == 0
                                ? "\(totalGroups) kelime grubunun tamamını biliyordun!"
                                : "\(totalGroups) gruptan \(knownGroupCount)’ini biliyordun • \(practicedGroupCount) grup pekiştirildi"
                        )
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textSecondary)
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.surfaceMuted(for: colorScheme), in: .capsule)
                }
            }

            HStack(spacing: 10) {
                VictoryStatPill(title: "DOĞRULUK", value: "%\(accuracy)", accent: ForestColor.success, theme: theme)
                VictoryStatPill(title: "MAX SERİ", value: "×\(maxStreak)", accent: ForestColor.warning, theme: theme)
                VictoryStatPill(title: "HATA", value: "\(mistakes)", accent: ForestColor.error, theme: theme)
            }

            VStack(spacing: 10) {
                if let onNextLevel, let nextLevelTitle {
                    Button(action: onNextLevel) {
                        HStack(spacing: 8) {
                            Text(nextLevelTitle)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(ArcadeButtonStyle(theme: theme, cornerRadius: 14))
                } else {
                    Button(action: onBackToMap) {
                        Text("Bölümlere Dön")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(ArcadeButtonStyle(theme: theme, cornerRadius: 14))
                }

                HStack(spacing: 10) {
                    Button(action: onReplay) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                            Text("Tekrar")
                        }
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(theme.surfaceMuted(for: colorScheme), in: .rect(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)

                    if onNextLevel != nil {
                        Button(action: onBackToMap) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.grid.2x2")
                                Text("Bölümler")
                            }
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(ForestColor.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(theme.surfaceMuted(for: colorScheme), in: .rect(cornerRadius: 14))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(22)
        .background {
            RoundedRectangle(cornerRadius: 24)
                .fill(theme.surfaceElevated(for: colorScheme))
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.08),
                    radius: 18,
                    y: 8
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(theme.border(for: colorScheme), lineWidth: 1.2)
                }
        }
        .task {
            await animateStars()
        }
    }

    private func animateStars() async {
        revealedStars = 0
        for step in 1...3 {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            revealedStars = step
        }
    }
}

#Preview("Gündüz") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        LevelVictoryView(
            level: GameLevel(number: 1, groups: [], theme: LevelTheme.forLevel(1)),
            stars: 3,
            accuracy: 96,
            maxStreak: 9,
            mistakes: 1,
            nextLevelTitle: "Bölüm 2",
            onNextLevel: {},
            onReplay: {},
            onBackToMap: {}
        )
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        LevelVictoryView(
            level: GameLevel(number: 1, groups: [], theme: LevelTheme.forLevel(1)),
            stars: 3,
            accuracy: 96,
            maxStreak: 9,
            mistakes: 1,
            nextLevelTitle: "Bölüm 2",
            onNextLevel: {},
            onReplay: {},
            onBackToMap: {}
        )
        .padding()
    }
    .preferredColorScheme(.dark)
}
