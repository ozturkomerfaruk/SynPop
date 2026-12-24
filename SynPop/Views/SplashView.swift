import SwiftUI

struct SplashView: View {
    let progress: Double
    let statusText: String
    var theme: LevelTheme = LevelTheme.forLevel(1)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var hasAppeared = false
    @State private var isBreathing = false

    private var clampedProgress: Double {
        min(1, max(0.08, progress))
    }

    var body: some View {
        ZStack {
            SynPopBackground(theme: theme)

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(theme.primary.opacity(colorScheme == .dark ? 0.18 : 0.13))
                            .frame(width: 122, height: 122)
                            .scaleEffect(isBreathing ? 1.08 : 0.96)

                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(theme.gradient)
                            .frame(width: 88, height: 88)
                            .overlay {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(
                                        Color.white.opacity(colorScheme == .dark ? 0.18 : 0.34),
                                        lineWidth: 1.2
                                    )
                            }
                            .shadow(
                                color: theme.primary.opacity(colorScheme == .dark ? 0.34 : 0.28),
                                radius: 16,
                                y: 8
                            )

                        Image(systemName: "leaf.fill")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    VStack(spacing: 4) {
                        Text("SynPop")
                            .font(.system(size: 38, weight: .black, design: .rounded))
                            .foregroundStyle(ForestColor.textPrimary)

                        Text("EŞ ANLAM ORMANI")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .tracking(1.8)
                            .foregroundStyle(ForestColor.textSecondary)
                    }
                }
                .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.90)
                .opacity(hasAppeared || reduceMotion ? 1 : 0)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("SynPop, Eş Anlam Ormanı")

                Spacer(minLength: 0)

                VStack(spacing: 10) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.surfaceMuted(for: colorScheme))
                            .overlay {
                                Capsule()
                                    .strokeBorder(theme.border(for: colorScheme), lineWidth: 0.8)
                            }

                        Capsule()
                            .fill(theme.gradient)
                            .scaleEffect(x: clampedProgress, y: 1, anchor: .leading)
                            .animation(
                                reduceMotion ? nil : .easeOut(duration: 0.25),
                                value: clampedProgress
                            )
                    }
                    .frame(width: 168, height: 6)
                    .clipShape(.capsule)

                    Text(statusText)
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .foregroundStyle(ForestColor.textSecondary)
                        .contentTransition(.opacity)
                }
                .padding(.bottom, 44)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(statusText)
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            guard !reduceMotion else {
                hasAppeared = true
                return
            }

            withAnimation(.spring(response: 0.48, dampingFraction: 0.78)) {
                hasAppeared = true
            }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
    }
}

#Preview("Gündüz") {
    SplashView(progress: 0.65, statusText: "Neredeyse hazır...", theme: LevelTheme.forEtap(1))
        .preferredColorScheme(.light)
}

#Preview("Gece") {
    SplashView(progress: 0.65, statusText: "Neredeyse hazır...", theme: LevelTheme.forEtap(2))
        .preferredColorScheme(.dark)
}
