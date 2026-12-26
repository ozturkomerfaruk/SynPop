import SwiftUI

struct GamePhaseDotsView: View {
    static let maxVisibleDotCount = 6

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
        isMistakeReview ? ForestColor.warning : theme.primary
    }

    private var usesCompactCounter: Bool {
        totalCount > Self.maxVisibleDotCount
    }

    var body: some View {
        Group {
            if usesCompactCounter {
                HStack(spacing: 5) {
                    Circle()
                        .fill(activePhaseAccent)
                        .frame(width: 7.5, height: 7.5)
                        .shadow(
                            color: activePhaseAccent.opacity(colorScheme == .dark ? 0.45 : 0.26),
                            radius: 2,
                            y: 0
                        )

                    Text("\(clampedCurrentIndex + 1)/\(totalCount)")
                        .font(.system(.caption2, design: .rounded, weight: .heavy))
                        .foregroundStyle(activePhaseAccent)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
            } else {
                HStack(spacing: totalCount >= Self.maxVisibleDotCount ? 4 : 5) {
                    ForEach(0..<max(0, totalCount), id: \.self) { index in
                        dotView(for: index)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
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
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.28),
            value: theme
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
            Circle()
                .fill(theme.primary.opacity(colorScheme == .dark ? 0.22 : 0.16))
                .overlay {
                    Circle()
                        .strokeBorder(
                            theme.primary.opacity(colorScheme == .dark ? 0.85 : 0.76),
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
        GamePhaseDotsView(currentIndex: 0, totalCount: 2)
        GamePhaseDotsView(currentIndex: 1, totalCount: 4)
        GamePhaseDotsView(currentIndex: 1, totalCount: 4, isMistakeReview: true)
        GamePhaseDotsView(currentIndex: 3, totalCount: 6)
        GamePhaseDotsView(currentIndex: 4, totalCount: 10)
        GamePhaseDotsView(currentIndex: 11, totalCount: 45, isMistakeReview: true)
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    VStack(spacing: 12) {
        GamePhaseDotsView(currentIndex: 0, totalCount: 2)
        GamePhaseDotsView(currentIndex: 1, totalCount: 4)
        GamePhaseDotsView(currentIndex: 1, totalCount: 4, isMistakeReview: true)
        GamePhaseDotsView(currentIndex: 3, totalCount: 6)
        GamePhaseDotsView(currentIndex: 4, totalCount: 10)
        GamePhaseDotsView(currentIndex: 11, totalCount: 45, isMistakeReview: true)
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.dark)
}
