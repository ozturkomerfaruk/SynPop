import SwiftUI

struct SynPopBackground: View {
    let theme: LevelTheme

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var primaryOrbOpacity: Double {
        colorScheme == .dark ? 0.25 : 0.20
    }

    private var secondaryOrbOpacity: Double {
        colorScheme == .dark ? 0.21 : 0.22
    }

    var body: some View {
        LinearGradient(
            colors: [
                theme.backgroundTop(for: colorScheme),
                theme.backgroundBottom(for: colorScheme),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            ZStack {
                softOrb(color: theme.primary.opacity(primaryOrbOpacity), diameter: 480)
                    .offset(x: -128, y: -230)

                softOrb(color: theme.secondary.opacity(secondaryOrbOpacity), diameter: 520)
                    .offset(x: 118, y: 248)

                softOrb(color: theme.primary.opacity(colorScheme == .dark ? 0.16 : 0.12), diameter: 380)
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
