import SwiftUI

struct GroupFindOptionButton: View {
    let term: SynonymTerm
    let theme: LevelTheme
    let state: GroupFindOptionState
    let isCompactGrid: Bool
    let isDenseGrid: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wrongShakeCount = 0

    private let cornerRadius: CGFloat = 16
    private let bottomLipPadding: CGFloat = 4

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                TermLabelView(
                    term: term,
                    alignment: .center,
                    font: labelFont,
                    accentColor: hintColor,
                    compact: true
                )
                .frame(maxWidth: .infinity, minHeight: minButtonHeight)
                .padding(.horizontal, isDenseGrid ? 14 : 16)
                .padding(.vertical, verticalPadding)

                if let statusSymbol {
                    Image(systemName: statusSymbol)
                        .font(.system(size: isDenseGrid ? 12 : 13, weight: .bold))
                        .foregroundStyle(statusSymbolColor)
                        .padding(.top, 6)
                        .padding(.trailing, 6)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        .accessibilityHidden(true)
                }
            }
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(lipColor)
                        .shadow(color: shadowColor, radius: shadowRadius, y: shadowYOffset)
                        .offset(y: lipOffset)

                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(surfaceStyle)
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
            .offset(y: cardVerticalOffset)
            .scaleEffect(cardScale)
            .opacity(cardOpacity)
            .modifier(ShakeModifier(trigger: wrongShakeCount))
            .padding(.bottom, bottomLipPadding)
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint(accessibilityHintText)
        .accessibilityAddTraits(isAccessibilitySelected ? .isSelected : [])
        .animation(
            reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.20),
            value: state
        )
        .onChange(of: state) { _, newState in
            if newState == .wrong {
                wrongShakeCount += 1
            }
        }
    }

    private var isLocked: Bool {
        switch state {
        case .idle, .selected:
            false
        case .confirmedCorrect, .wrong, .correct, .dimmedDistractor:
            true
        }
    }

    private var isAccessibilitySelected: Bool {
        switch state {
        case .selected, .confirmedCorrect, .correct:
            true
        case .idle, .wrong, .dimmedDistractor:
            false
        }
    }

    private var labelFont: Font {
        if isDenseGrid {
            return .system(size: 16.5, weight: .bold, design: .rounded)
        }
        if isCompactGrid {
            return .system(size: 18, weight: .bold, design: .rounded)
        }
        return .system(size: 19.5, weight: .bold, design: .rounded)
    }

    private var minButtonHeight: CGFloat {
        if isDenseGrid { return 54 }
        if isCompactGrid { return 64 }
        return 74
    }

    private var verticalPadding: CGFloat {
        if isDenseGrid { return 8 }
        if isCompactGrid { return 10 }
        return 12
    }

    private var statusSymbol: String? {
        switch state {
        case .idle, .dimmedDistractor:
            nil
        case .selected:
            "checkmark.circle.fill"
        case .confirmedCorrect:
            "checkmark.circle.fill"
        case .wrong:
            "xmark.circle.fill"
        case .correct:
            "checkmark.circle.fill"
        }
    }

    private var statusSymbolColor: Color {
        switch state {
        case .idle, .dimmedDistractor:
            .clear
        case .selected:
            Color.white.opacity(0.92)
        case .confirmedCorrect:
            ForestColor.success
        case .wrong:
            ForestColor.error
        case .correct:
            ForestColor.success
        }
    }

    private var surfaceStyle: AnyShapeStyle {
        switch state {
        case .idle:
            AnyShapeStyle(theme.surfaceElevated(for: colorScheme))
        case .selected:
            AnyShapeStyle(
                LinearGradient(
                    colors: [theme.primary, theme.secondary],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .confirmedCorrect:
            AnyShapeStyle(ForestColor.successSurface)
        case .wrong:
            AnyShapeStyle(ForestColor.errorSurface)
        case .correct:
            AnyShapeStyle(ForestColor.successSurface)
        case .dimmedDistractor:
            AnyShapeStyle(theme.surfaceMuted(for: colorScheme))
        }
    }

    private var lipColor: Color {
        switch state {
        case .idle:
            colorScheme == .dark
                ? theme.secondary.opacity(0.42)
                : theme.primary.opacity(0.24)
        case .selected:
            theme.secondary.opacity(0.86)
        case .confirmedCorrect:
            ForestColor.success.opacity(0.68)
        case .wrong:
            ForestColor.error.opacity(0.48)
        case .correct:
            ForestColor.success.opacity(0.72)
        case .dimmedDistractor:
            theme.primary.opacity(0.18)
        }
    }

    private var borderColor: Color {
        switch state {
        case .idle:
            colorScheme == .dark
                ? theme.primary.opacity(0.36)
                : theme.primary.opacity(0.28)
        case .selected:
            theme.primary
        case .confirmedCorrect:
            ForestColor.success
        case .wrong:
            ForestColor.error.opacity(0.85)
        case .correct:
            ForestColor.success
        case .dimmedDistractor:
            theme.primary.opacity(0.16)
        }
    }

    private var borderWidth: CGFloat {
        switch state {
        case .idle, .dimmedDistractor: 1.2
        case .wrong: 1.6
        case .selected, .confirmedCorrect, .correct: 2.0
        }
    }

    private var lipOffset: CGFloat {
        switch state {
        case .selected, .wrong, .dimmedDistractor: 1.5
        case .idle, .confirmedCorrect, .correct: 3.5
        }
    }

    private var cardVerticalOffset: CGFloat {
        guard !reduceMotion else { return 0 }
        return state == .selected ? 1.5 : 0
    }

    private var cardScale: CGFloat {
        guard !reduceMotion else { return 1 }
        switch state {
        case .correct: return 1.02
        case .dimmedDistractor: return 0.97
        case .idle, .selected, .confirmedCorrect, .wrong: return 1
        }
    }

    private var cardOpacity: Double {
        switch state {
        case .dimmedDistractor: 0.54
        case .wrong: 0.74
        case .idle, .selected, .confirmedCorrect, .correct: 1
        }
    }

    private var shadowColor: Color {
        switch state {
        case .idle:
            theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.09)
        case .selected:
            theme.primary.opacity(colorScheme == .dark ? 0.36 : 0.26)
        case .confirmedCorrect:
            ForestColor.success.opacity(colorScheme == .dark ? 0.26 : 0.18)
        case .wrong:
            ForestColor.error.opacity(0.16)
        case .correct:
            ForestColor.success.opacity(colorScheme == .dark ? 0.30 : 0.22)
        case .dimmedDistractor:
            .clear
        }
    }

    private var shadowRadius: CGFloat {
        switch state {
        case .selected, .correct: 8
        case .confirmedCorrect: 6
        case .idle: 4
        case .wrong: 3
        case .dimmedDistractor: 0
        }
    }

    private var shadowYOffset: CGFloat {
        switch state {
        case .selected, .correct: 3
        case .idle, .confirmedCorrect: 2
        case .wrong: 1
        case .dimmedDistractor: 0
        }
    }

    private var topHighlightGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(
                    state == .selected ? 0.34 : (colorScheme == .dark ? 0.08 : 0.80)
                ),
                Color.clear,
            ],
            startPoint: .top,
            endPoint: .center
        )
    }

    private var textColor: Color {
        switch state {
        case .idle, .confirmedCorrect, .correct:
            ForestColor.textPrimary
        case .selected:
            .white
        case .wrong:
            ForestColor.error
        case .dimmedDistractor:
            ForestColor.textMuted
        }
    }

    private var hintColor: Color {
        switch state {
        case .idle:
            theme.hintAccent
        case .selected:
            Color.white.opacity(0.88)
        case .confirmedCorrect, .correct:
            ForestColor.success
        case .wrong:
            ForestColor.error.opacity(0.85)
        case .dimmedDistractor:
            ForestColor.textMuted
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
            return baseTerm
        case .selected:
            return "\(baseTerm), seçili"
        case .confirmedCorrect:
            return "\(baseTerm), doğru eş anlamlı olarak onaylandı"
        case .wrong:
            return "\(baseTerm), hatalı seçim"
        case .correct:
            return "\(baseTerm), doğru eş anlamlı"
        case .dimmedDistractor:
            return "\(baseTerm), çeldirici"
        }
    }

    private var accessibilityHintText: String {
        switch state {
        case .idle:
            "Seçmek için dokun"
        case .selected:
            "Seçimi kaldırmak için dokun"
        case .confirmedCorrect, .wrong, .correct, .dimmedDistractor:
            ""
        }
    }
}

#Preview("Gündüz") {
    let theme = LevelTheme.forEtap(1)
    ZStack {
        SynPopBackground(theme: theme)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            GroupFindOptionButton(term: SynonymTerm(raw: "debunk"), theme: theme, state: .idle, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "discredit (a claim)"), theme: theme, state: .selected, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "disprove"), theme: theme, state: .confirmedCorrect, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "refute"), theme: theme, state: .correct, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "accord (formal)"), theme: theme, state: .wrong, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "trial (scientific)"), theme: theme, state: .dimmedDistractor, isCompactGrid: false, isDenseGrid: false) {}
        }
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let theme = LevelTheme.forEtap(2)
    ZStack {
        SynPopBackground(theme: theme)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            GroupFindOptionButton(term: SynonymTerm(raw: "debunk"), theme: theme, state: .idle, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "discredit (a claim)"), theme: theme, state: .selected, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "disprove"), theme: theme, state: .confirmedCorrect, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "refute"), theme: theme, state: .correct, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "accord (formal)"), theme: theme, state: .wrong, isCompactGrid: false, isDenseGrid: false) {}
            GroupFindOptionButton(term: SynonymTerm(raw: "trial (scientific)"), theme: theme, state: .dimmedDistractor, isCompactGrid: false, isDenseGrid: false) {}
        }
        .padding()
    }
    .preferredColorScheme(.dark)
}
