import SwiftUI

struct SynPopBackground: View {
    let theme: LevelTheme

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var orbOpacity: Double {
        colorScheme == .dark ? 0.24 : 0.30
    }

    var body: some View {
        LinearGradient(
            colors: [ForestColor.bgTop, ForestColor.bgBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            ZStack {
                softOrb(color: ForestColor.orbPrimary.opacity(orbOpacity), diameter: 480)
                    .offset(x: -128, y: -230)

                softOrb(color: ForestColor.orbSecondary.opacity(orbOpacity), diameter: 520)
                    .offset(x: 118, y: 248)

                softOrb(color: theme.primary.opacity(colorScheme == .dark ? 0.18 : 0.13), diameter: 380)
                    .offset(x: 108, y: -172)
            }
            .allowsHitTesting(false)
        }
        .clipped()
        .ignoresSafeArea()
        .animation(
            reduceMotion ? .easeInOut(duration: 0.18) : .easeInOut(duration: 0.55),
            value: theme
        )
    }

    private func softOrb(color: Color, diameter: CGFloat) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [color, color.opacity(0.35), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter / 2
                )
            )
            .frame(width: diameter, height: diameter)
    }
}

#Preview("Gündüz") {
    SynPopBackground(theme: LevelTheme.forLevel(1))
        .preferredColorScheme(.light)
}

#Preview("Gece") {
    SynPopBackground(theme: LevelTheme.forLevel(1))
        .preferredColorScheme(.dark)
}
