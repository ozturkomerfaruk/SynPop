import CoreGraphics
import SwiftUI

struct FlashcardDeckCardView: View {
    let card: FlashcardCard
    let theme: LevelTheme
    let isTopCard: Bool
    let isFlipped: Bool
    let isSpeaking: Bool
    let isDragging: Bool
    let swipeProgress: CGFloat
    let onFlip: () -> Void
    let onSpeak: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var knownStampOpacity: Double {
        guard isTopCard, swipeProgress > 0.14 else { return 0 }
        return min(1, Double((swipeProgress - 0.14) / 0.50))
    }

    private var unknownStampOpacity: Double {
        guard isTopCard, swipeProgress < -0.14 else { return 0 }
        return min(1, Double((-swipeProgress - 0.14) / 0.50))
    }

    private var directionalTintColor: Color? {
        guard isTopCard else { return nil }
        if swipeProgress > 0.08 {
            return ForestColor.success
        }
        if swipeProgress < -0.08 {
            return ForestColor.error
        }
        return nil
    }

    private var directionalStrength: Double {
        min(1, Double(abs(swipeProgress)))
    }

    private var cardBorderColor: Color {
        if let tint = directionalTintColor {
            return tint.opacity(0.45 + 0.50 * directionalStrength)
        }
        return theme.primary.opacity(colorScheme == .dark ? 0.44 : 0.28)
    }

    private var frontWordFont: Font {
        let count = card.frontTerm.word.count
        if count <= 10 {
            return .system(size: 44, weight: .black, design: .rounded)
        }
        if count <= 16 {
            return .system(size: 38, weight: .black, design: .rounded)
        }
        return .system(size: 32, weight: .black, design: .rounded)
    }

    private var synonymFont: Font {
        switch card.backSynonyms.count {
        case 1:
            let count = card.backSynonyms[0].word.count
            return .system(size: count <= 14 ? 34 : 28, weight: .black, design: .rounded)
        case 2:
            return .system(size: 24, weight: .bold, design: .rounded)
        default:
            return .system(size: 20, weight: .bold, design: .rounded)
        }
    }

    var body: some View {
        ZStack {
            if !isTopCard {
                frontFace
            } else if reduceMotion {
                if isFlipped {
                    backFace
                        .transition(.opacity)
                } else {
                    frontFace
                        .transition(.opacity)
                }
            } else {
                frontFace
                    .modifier(CardFlipFaceModifier(angle: isFlipped ? 180 : 0, isBack: false))

                backFace
                    .modifier(CardFlipFaceModifier(angle: isFlipped ? 180 : 0, isBack: true))
            }
        }
        .animation(
            reduceMotion
                ? .easeInOut(duration: 0.16)
                : .spring(response: 0.38, dampingFraction: 0.82),
            value: isFlipped
        )
        .overlay(alignment: .topLeading) {
            if knownStampOpacity > 0.01 {
                swipeBadge(
                    systemImage: "checkmark",
                    color: ForestColor.success,
                    surface: ForestColor.successSurface,
                    rotation: reduceMotion ? 0 : -12
                )
                .padding(.top, 18)
                .padding(.leading, 18)
                .opacity(knownStampOpacity)
                .scaleEffect(0.85 + 0.15 * knownStampOpacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if unknownStampOpacity > 0.01 {
                swipeBadge(
                    systemImage: "xmark",
                    color: ForestColor.error,
                    surface: ForestColor.errorSurface,
                    rotation: reduceMotion ? 0 : 12
                )
                .padding(.top, 18)
                .padding(.trailing, 18)
                .opacity(unknownStampOpacity)
                .scaleEffect(0.85 + 0.15 * unknownStampOpacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .contentShape(.rect(cornerRadius: 28, style: .continuous))
        .onTapGesture {
            guard isTopCard else { return }
            onFlip()
        }
    }

    private var frontWordAccessibilityLabel: String {
        if let hint = card.frontTerm.hint {
            return "\(card.frontTerm.word), \(hint)"
        }
        return card.frontTerm.word
    }

    private func speakFrontTerm() {
        onSpeak(card.frontTerm)
    }

    private var frontWordLabel: some View {
        TermLabelView(
            term: card.frontTerm,
            alignment: .center,
            font: frontWordFont,
            accentColor: theme.hintAccent
        )
        .foregroundStyle(ForestColor.textPrimary)
    }

    private var frontFace: some View {
        cardShell {
            Group {
                if isTopCard {
                    Button(action: speakFrontTerm) {
                        frontWordLabel
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(.rect(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(FlashcardWordButtonStyle(isDragging: isDragging))
                    .accessibilityLabel(frontWordAccessibilityLabel)
                    .accessibilityHint("Seslendirmek için dokun")
                    .accessibilityInputLabels([card.frontTerm.word])
                    .padding(.horizontal, 10)
                    .padding(.vertical, 12)
                } else {
                    frontWordLabel
                        .padding(.horizontal, 24)
                        .padding(.vertical, 24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if isTopCard {
                    Button("Kelimeyi seslendir", systemImage: "speaker.wave.2.fill", action: speakFrontTerm)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(isSpeaking ? theme.primary : ForestColor.textSecondary)
                        .symbolEffect(.variableColor.iterative, isActive: isSpeaking)
                        .frame(width: 36, height: 36)
                        .background(
                            isSpeaking
                                ? theme.primary.opacity(colorScheme == .dark ? 0.22 : 0.14)
                                : theme.surface(for: colorScheme),
                            in: .circle
                        )
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    isSpeaking
                                        ? theme.primary.opacity(0.55)
                                        : theme.border(for: colorScheme),
                                    lineWidth: 1
                                )
                        }
                        .buttonStyle(
                            FlashcardWordButtonStyle(
                                isDragging: isDragging,
                                pressedScale: 0.92,
                                pressedOpacity: 0.78
                            )
                        )
                        .padding(16)
                }
            }
        }
    }

    private var backFace: some View {
        cardShell {
            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text(card.frontTerm.word)
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textMuted)
                        .lineLimit(1)

                    if let hint = card.frontTerm.hint {
                        Text("(\(hint))")
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(theme.hintAccent.opacity(0.85))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 0)

                if card.backSynonyms.count > 3 {
                    ScrollView {
                        backSynonymsList
                    }
                    .scrollIndicators(.hidden)
                } else {
                    backSynonymsList
                }

                Spacer(minLength: 0)
            }
            .padding(22)
        }
    }

    private var backSynonymsList: some View {
        VStack(spacing: 10) {
            ForEach(card.backSynonyms) { synonym in
                Button {
                    onSpeak(synonym)
                } label: {
                    HStack(spacing: 10) {
                        TermLabelView(
                            term: synonym,
                            alignment: card.backSynonyms.count == 1 ? .center : .leading,
                            font: synonymFont,
                            accentColor: theme.hintAccent
                        )
                        .foregroundStyle(ForestColor.textPrimary)
                        .frame(
                            maxWidth: .infinity,
                            alignment: card.backSynonyms.count == 1 ? .center : .leading
                        )

                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.primary)
                            .frame(width: 32, height: 32)
                            .background(
                                theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.12),
                                in: .circle
                            )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, card.backSynonyms.count == 1 ? 20 : 12)
                    .background(
                        theme.surface(for: colorScheme),
                        in: .rect(cornerRadius: 18, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                    }
                }
                .buttonStyle(
                    FlashcardWordButtonStyle(
                        isDragging: isDragging,
                        pressedScale: 0.98,
                        pressedOpacity: 0.85
                    )
                )
                .accessibilityLabel("\(synonym.word), seslendir")
            }
        }
    }

    @ViewBuilder
    private func cardShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(isTopCard ? theme.surfaceElevated(for: colorScheme) : theme.surface(for: colorScheme))
                        .shadow(
                            color: isTopCard
                                ? Color.black.opacity(colorScheme == .dark ? 0.42 : 0.13)
                                : .clear,
                            radius: isTopCard ? 16 : 0,
                            y: isTopCard ? 9 : 0
                        )

                    if let tint = directionalTintColor {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(tint.opacity(0.11 * directionalStrength))
                    }

                    if isTopCard {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.16 : 0.78),
                                        Color.clear,
                                    ],
                                    startPoint: .top,
                                    endPoint: .center
                                ),
                                lineWidth: 1
                            )
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(cardBorderColor, lineWidth: isTopCard ? 1.5 : 1.3)
                }
            }
    }

    private func swipeBadge(
        systemImage: String,
        color: Color,
        surface: Color,
        rotation: Double
    ) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 18, weight: .black))
            .foregroundStyle(color)
            .frame(width: 42, height: 42)
            .background(surface, in: .circle)
            .overlay {
                Circle()
                    .strokeBorder(color, lineWidth: 2)
            }
            .shadow(color: color.opacity(0.26), radius: 6, y: 2)
            .rotationEffect(.degrees(rotation))
    }
}

#Preview("Gündüz") {
    let g1 = SynonymGroup(terms: [SynonymTerm(raw: "use"), SynonymTerm(raw: "employ (a method)")])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardDeckCardView(
            card: FlashcardCard(group: g1, frontTerm: g1.terms[0]),
            theme: LevelTheme.forLevel(1),
            isTopCard: true,
            isFlipped: false,
            isSpeaking: true,
            isDragging: false,
            swipeProgress: 0,
            onFlip: {},
            onSpeak: { _ in }
        )
        .frame(maxWidth: 356, maxHeight: 472)
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let group = SynonymGroup(terms: [SynonymTerm(raw: "use"), SynonymTerm(raw: "employ (a method)")])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardDeckCardView(
            card: FlashcardCard(group: group, frontTerm: group.terms[0]),
            theme: LevelTheme.forLevel(1),
            isTopCard: true,
            isFlipped: false,
            isSpeaking: false,
            isDragging: false,
            swipeProgress: -0.65,
            onFlip: {},
            onSpeak: { _ in }
        )
        .frame(maxWidth: 356, maxHeight: 472)
        .padding()
    }
    .preferredColorScheme(.dark)
}
