import SwiftUI

struct OddOneOutCardButton: View {
    let indexNumber: Int
    let term: SynonymTerm
    let theme: LevelTheme
    let state: OddOneOutCardState
    let isDisabled: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wrongShakeCount = 0

    private let cornerRadius: CGFloat = 18
    private let bottomLipPadding: CGFloat = 4

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                leadingBadge

                TermLabelView(
                    term: term,
                    alignment: .leading,
                    font: .system(size: 21, weight: .bold, design: .rounded),
                    accentColor: hintColor,
                    compact: true
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if let statusInfo {
                    HStack(spacing: 5) {
                        Text(statusInfo.title)
                            .font(.system(.caption2, design: .rounded, weight: .black))
                        Image(systemName: statusInfo.systemImage)
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(statusInfo.foreground)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(statusInfo.background, in: .capsule)
                    .fixedSize(horizontal: true, vertical: false)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 78)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(lipColor)
                        .shadow(color: shadowColor, radius: shadowRadius, y: shadowYOffset)
                        .offset(y: lipOffset)

                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(surfaceColor)
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(topHighlightGradient, lineWidth: 1)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(borderColor, lineWidth: borderWidth)
                        }
                }
            }
            .foregroundStyle(textColor)
            .offset(x: cardHorizontalOffset)
            .scaleEffect(cardScale)
            .opacity(cardOpacity)
            .modifier(ShakeModifier(trigger: wrongShakeCount))
            .padding(.bottom, bottomLipPadding)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint(state == .idle ? "Eş anlamlı olmayan kelimeyi seçmek için dokun" : "")
        .animation(
            reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.22),
            value: state
        )
        .onChange(of: state) { _, newState in
            if newState == .wrong {
                wrongShakeCount += 1
            }
        }
    }

    private var leadingBadge: some View {
        ZStack {
            switch state {
            case .idle:
                Text("\(indexNumber)")
                    .font(.system(.subheadline, design: .rounded, weight: .black))
                    .monospacedDigit()
            case .wrong:
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .black))
            case .eliminatedOdd:
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .black))
            case .revealedSynonym:
                Image(systemName: "link")
                    .font(.system(size: 14, weight: .black))
            }
        }
        .foregroundStyle(badgeForeground)
        .frame(width: 32, height: 32)
        .background(badgeBackground, in: .rect(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private var statusInfo: (title: String, systemImage: String, foreground: Color, background: Color)? {
        switch state {
        case .idle:
            return nil
        case .wrong:
            return (
                title: "Eş anlamlı",
                systemImage: "xmark.circle.fill",
                foreground: ForestColor.error,
                background: ForestColor.error.opacity(colorScheme == .dark ? 0.22 : 0.14)
            )
        case .eliminatedOdd:
            return (
                title: "Farklı",
                systemImage: "checkmark.circle.fill",
                foreground: theme.primary,
                background: theme.primary.opacity(colorScheme == .dark ? 0.24 : 0.15)
            )
        case .revealedSynonym:
            return (
                title: "Eş anlam",
                systemImage: "checkmark.circle.fill",
                foreground: ForestColor.success,
                background: ForestColor.success.opacity(colorScheme == .dark ? 0.24 : 0.14)
            )
        }
    }

    private var surfaceColor: Color {
        switch state {
        case .idle:
            theme.surfaceElevated(for: colorScheme)
        case .wrong:
            ForestColor.errorSurface
        case .eliminatedOdd:
            theme.surfaceMuted(for: colorScheme)
        case .revealedSynonym:
            ForestColor.successSurface
        }
    }

    private var lipColor: Color {
        switch state {
        case .idle:
            colorScheme == .dark
                ? theme.secondary.opacity(0.42)
                : theme.primary.opacity(0.24)
        case .wrong:
            ForestColor.error.opacity(0.55)
        case .eliminatedOdd:
            theme.primary.opacity(0.32)
        case .revealedSynonym:
            ForestColor.success.opacity(0.72)
        }
    }

    private var borderColor: Color {
        switch state {
        case .idle:
            colorScheme == .dark
                ? theme.primary.opacity(0.36)
                : theme.primary.opacity(0.28)
        case .wrong:
            ForestColor.error.opacity(0.85)
        case .eliminatedOdd:
            theme.primary.opacity(0.55)
        case .revealedSynonym:
            ForestColor.success
        }
    }

    private var borderWidth: CGFloat {
        switch state {
        case .idle: 1.2
        case .wrong, .eliminatedOdd: 1.6
        case .revealedSynonym: 2.0
        }
    }

    private var lipOffset: CGFloat {
        switch state {
        case .eliminatedOdd: 1.5
        case .idle, .wrong, .revealedSynonym: 3.5
        }
    }

    private var shadowColor: Color {
        switch state {
        case .idle:
            theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.09)
        case .wrong:
            ForestColor.error.opacity(0.20)
        case .eliminatedOdd:
            Color.clear
        case .revealedSynonym:
            ForestColor.success.opacity(colorScheme == .dark ? 0.30 : 0.22)
        }
    }

    private var shadowRadius: CGFloat {
        state == .revealedSynonym ? 9 : 4
    }

    private var shadowYOffset: CGFloat {
        state == .revealedSynonym ? 3 : 2
    }

    private var topHighlightGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.08 : 0.80),
                Color.clear,
            ],
            startPoint: .top,
            endPoint: .center
        )
    }

    private var badgeBackground: Color {
        switch state {
        case .idle:
            theme.primary.opacity(colorScheme == .dark ? 0.22 : 0.14)
        case .wrong:
            ForestColor.error.opacity(0.22)
        case .eliminatedOdd:
            theme.primary
        case .revealedSynonym:
            ForestColor.success
        }
    }

    private var badgeForeground: Color {
        switch state {
        case .idle:
            theme.primary
        case .wrong:
            ForestColor.error
        case .eliminatedOdd, .revealedSynonym:
            .white
        }
    }

    private var textColor: Color {
        switch state {
        case .idle, .revealedSynonym:
            ForestColor.textPrimary
        case .wrong:
            ForestColor.textMuted
        case .eliminatedOdd:
            ForestColor.textSecondary
        }
    }

    private var hintColor: Color {
        switch state {
        case .idle:
            theme.hintAccent
        case .wrong:
            ForestColor.error.opacity(0.75)
        case .eliminatedOdd:
            theme.primary.opacity(0.85)
        case .revealedSynonym:
            ForestColor.success
        }
    }

    private var cardScale: CGFloat {
        guard !reduceMotion else { return 1 }
        switch state {
        case .idle, .wrong: return 1
        case .eliminatedOdd: return 0.95
        case .revealedSynonym: return 1.02
        }
    }

    private var cardHorizontalOffset: CGFloat {
        guard !reduceMotion else { return 0 }
        return state == .eliminatedOdd ? 10 : 0
    }

    private var cardOpacity: Double {
        switch state {
        case .idle, .revealedSynonym: 1
        case .wrong: 0.68
        case .eliminatedOdd: reduceMotion ? 0.72 : 0.64
        }
    }

    private var accessibilityLabelText: String {
        let baseTerm: String
        if let hint = term.hint {
            baseTerm = "\(term.word), \(hint)"
        } else {
            baseTerm = term.word
        }

        switch state {
        case .idle:
            return "\(indexNumber). kart, \(baseTerm)"
        case .wrong:
            return "\(indexNumber). kart, \(baseTerm), eş anlamlı, yanlış seçim"
        case .eliminatedOdd:
            return "\(indexNumber). kart, \(baseTerm), farklı kelime, doğru seçim"
        case .revealedSynonym:
            return "\(indexNumber). kart, \(baseTerm), eş anlamlı çift"
        }
    }
}

#Preview("Gündüz") {
    let theme = LevelTheme.forEtap(1)
    ZStack {
        SynPopBackground(theme: theme)
        VStack(spacing: 12) {
            OddOneOutCardButton(indexNumber: 1, term: SynonymTerm(raw: "contract (disease)"), theme: theme, state: .idle, isDisabled: false) {}
            OddOneOutCardButton(indexNumber: 2, term: SynonymTerm(raw: "meager"), theme: theme, state: .eliminatedOdd, isDisabled: true) {}
            OddOneOutCardButton(indexNumber: 3, term: SynonymTerm(raw: "catch (disease)"), theme: theme, state: .revealedSynonym, isDisabled: true) {}
            OddOneOutCardButton(indexNumber: 1, term: SynonymTerm(raw: "indispensable"), theme: theme, state: .wrong, isDisabled: true) {}
        }
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let theme = LevelTheme.forEtap(2)
    ZStack {
        SynPopBackground(theme: theme)
        VStack(spacing: 12) {
            OddOneOutCardButton(indexNumber: 1, term: SynonymTerm(raw: "contract (disease)"), theme: theme, state: .idle, isDisabled: false) {}
            OddOneOutCardButton(indexNumber: 2, term: SynonymTerm(raw: "meager"), theme: theme, state: .eliminatedOdd, isDisabled: true) {}
            OddOneOutCardButton(indexNumber: 3, term: SynonymTerm(raw: "catch (disease)"), theme: theme, state: .revealedSynonym, isDisabled: true) {}
            OddOneOutCardButton(indexNumber: 1, term: SynonymTerm(raw: "indispensable"), theme: theme, state: .wrong, isDisabled: true) {}
        }
        .padding()
    }
    .preferredColorScheme(.dark)
}
