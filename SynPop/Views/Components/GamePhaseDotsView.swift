import SwiftUI

struct GamePhaseDotsView: View {
    let currentIndex: Int
    let totalCount: Int
    var theme: LevelTheme = LevelTheme.forEtap(0)
    var isMistakeReview = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clampedCurrentIndex: Int {
        guard totalCount > 0 else { return 0 }
        return min(max(currentIndex, 0), totalCount - 1)
    }

    private var activePhaseAccent: Color {
        isMistakeReview
            ? ForestColor.warning
            : GamePhaseTheme.forPhase(clampedCurrentIndex).primary
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(0, totalCount), id: \.self) { index in
                dotView(for: index)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(theme.surface(for: colorScheme), in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(
                    activePhaseAccent.opacity(colorScheme == .dark ? 0.42 : 0.32),
                    lineWidth: 1
                )
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.74),
            value: clampedCurrentIndex
        )
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.22),
            value: isMistakeReview
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Faz \(clampedCurrentIndex + 1)/\(max(1, totalCount))")
    }

    @ViewBuilder
    private func dotView(for index: Int) -> some View {
        if index == clampedCurrentIndex {
            Circle()
                .fill(activePhaseAccent)
                .frame(width: 8.5, height: 8.5)
                .shadow(
                    color: activePhaseAccent.opacity(colorScheme == .dark ? 0.45 : 0.26),
                    radius: 2.5,
                    y: 0
                )
        } else if index < clampedCurrentIndex {
            let phaseColor = GamePhaseTheme.forPhase(index).primary
            Circle()
                .fill(phaseColor.opacity(colorScheme == .dark ? 0.20 : 0.14))
                .overlay {
                    Circle()
                        .strokeBorder(
                            phaseColor.opacity(colorScheme == .dark ? 0.85 : 0.76),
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
        GamePhaseDotsView(currentIndex: 0, totalCount: 3)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3)
        GamePhaseDotsView(currentIndex: 2, totalCount: 3)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3, isMistakeReview: true)
        GamePhaseDotsView(currentIndex: 3, totalCount: 5)
        GamePhaseDotsView(currentIndex: 5, totalCount: 6)
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    VStack(spacing: 12) {
        GamePhaseDotsView(currentIndex: 0, totalCount: 3)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3)
        GamePhaseDotsView(currentIndex: 2, totalCount: 3)
        GamePhaseDotsView(currentIndex: 1, totalCount: 3, isMistakeReview: true)
        GamePhaseDotsView(currentIndex: 3, totalCount: 5)
        GamePhaseDotsView(currentIndex: 5, totalCount: 6)
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.dark)
}
