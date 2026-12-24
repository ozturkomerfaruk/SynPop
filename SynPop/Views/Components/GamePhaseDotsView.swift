import SwiftUI

struct GamePhaseDotsView: View {
    let currentIndex: Int
    let totalCount: Int
    let accentColor: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clampedCurrentIndex: Int {
        guard totalCount > 0 else { return 0 }
        return min(max(currentIndex, 0), totalCount - 1)
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(0, totalCount), id: \.self) { index in
                dotView(for: index)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(ForestColor.surface, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(ForestColor.border.opacity(0.8), lineWidth: 1)
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.74),
            value: clampedCurrentIndex
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Faz \(clampedCurrentIndex + 1)/\(max(1, totalCount))")
    }

    @ViewBuilder
    private func dotView(for index: Int) -> some View {
        if index == clampedCurrentIndex {
            Circle()
                .fill(accentColor)
                .frame(width: 8.5, height: 8.5)
                .shadow(
                    color: accentColor.opacity(colorScheme == .dark ? 0.45 : 0.26),
                    radius: 2.5,
                    y: 0
                )
        } else if index < clampedCurrentIndex {
            Circle()
                .fill(accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12))
                .overlay {
                    Circle()
                        .strokeBorder(
                            accentColor.opacity(colorScheme == .dark ? 0.82 : 0.72),
                            lineWidth: 1.5
                        )
                }
                .frame(width: 7, height: 7)
        } else {
            Circle()
                .strokeBorder(
                    ForestColor.textMuted.opacity(colorScheme == .dark ? 0.62 : 0.52),
                    lineWidth: 1.4
                )
                .frame(width: 7, height: 7)
        }
    }
}

#Preview("Gündüz") {
    VStack(spacing: 12) {
        GamePhaseDotsView(currentIndex: 0, totalCount: 3, accentColor: LevelTheme.daily.primary)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3, accentColor: ForestColor.quizAccent)
        GamePhaseDotsView(currentIndex: 2, totalCount: 3, accentColor: ForestColor.oddAccent)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3, accentColor: ForestColor.warning)
        GamePhaseDotsView(currentIndex: 2, totalCount: 5, accentColor: ForestColor.primary)
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    VStack(spacing: 12) {
        GamePhaseDotsView(currentIndex: 0, totalCount: 3, accentColor: LevelTheme.daily.primary)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3, accentColor: ForestColor.quizAccent)
        GamePhaseDotsView(currentIndex: 2, totalCount: 3, accentColor: ForestColor.oddAccent)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3, accentColor: ForestColor.warning)
        GamePhaseDotsView(currentIndex: 2, totalCount: 5, accentColor: ForestColor.primary)
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.dark)
}
