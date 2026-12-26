import CoreGraphics
import SwiftUI

struct FlashcardDeckCardView: View {
    let card: FlashcardCard
    let theme: LevelTheme
    let isFlipped: Bool
    let swipeProgress: CGFloat
    let onFlip: () -> Void
    let onSpeak: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var knownStampOpacity: Double {
        guard swipeProgress > 0.12 else { return 0 }
        return min(1, Double((swipeProgress - 0.12) / 0.55))
    }

    private var unknownStampOpacity: Double {
        guard swipeProgress < -0.12 else { return 0 }
        return min(1, Double((-swipeProgress - 0.12) / 0.55))
    }

    private var directionalTintColor: Color? {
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
            return tint.opacity(0.35 + 0.55 * directionalStrength)
        }
        return theme.primary.opacity(colorScheme == .dark ? 0.44 : 0.30)
    }

    private var cardLipColor: Color {
        if let tint = directionalTintColor {
            return tint.opacity(colorScheme == .dark ? 0.45 : 0.32)
        }
        return theme.primary.opacity(colorScheme == .dark ? 0.34 : 0.22)
    }

    var body: some View {
        ZStack {
            if reduceMotion {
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
                : .spring(response: 0.42, dampingFraction: 0.82),
            value: isFlipped
        )
        .overlay(alignment: .topLeading) {
            if knownStampOpacity > 0.01 {
                swipeStamp(
                    title: "BİLİYORUM",
                    systemImage: "checkmark.circle.fill",
                    color: ForestColor.success,
                    rotation: reduceMotion ? 0 : -10
                )
                .padding(.top, 20)
                .padding(.leading, 18)
                .opacity(knownStampOpacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if unknownStampOpacity > 0.01 {
                swipeStamp(
                    title: "BİLMİYORUM",
                    systemImage: "xmark.circle.fill",
                    color: ForestColor.error,
                    rotation: reduceMotion ? 0 : 10
                )
                .padding(.top, 20)
                .padding(.trailing, 18)
                .opacity(unknownStampOpacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .contentShape(.rect(cornerRadius: 26, style: .continuous))
        .onTapGesture {
            onFlip()
        }
    }

    private var frontFace: some View {
        cardShell {
            VStack(spacing: 16) {
                HStack(spacing: 8) {
                    Text("KELİME")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(theme.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.12),
                            in: .capsule
                        )

                    Spacer()

                    Button("Kelimeyi seslendir", systemImage: "speaker.wave.2.fill") {
                        onSpeak(card.frontTerm)
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.primary)
                    .frame(width: 38, height: 38)
                    .background(theme.surface(for: colorScheme), in: .circle)
                    .overlay {
                        Circle()
                            .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 12)

                VStack(spacing: 12) {
                    TermLabelView(
                        term: card.frontTerm,
                        alignment: .center,
                        font: .system(size: 32, weight: .black, design: .rounded),
                        accentColor: theme.hintAccent
                    )
                    .foregroundStyle(ForestColor.textPrimary)
                    .padding(.horizontal, 8)

                    if card.backSynonyms.count > 1 {
                        Text("\(card.backSynonyms.count) eş anlamlı")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(ForestColor.textSecondary)
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(theme.surfaceMuted(for: colorScheme), in: .capsule)
                    }
                }

                Spacer(minLength: 12)

                HStack(spacing: 6) {
                    Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                        .font(.system(size: 12, weight: .bold))
                    Text("Eş anlamlıları görmek için dokun")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                }
                .foregroundStyle(ForestColor.textMuted)
            }
            .padding(22)
        }
    }

    private var backFace: some View {
        cardShell {
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    Text(card.frontTerm.word)
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(theme.surfaceMuted(for: colorScheme), in: .capsule)

                    Spacer(minLength: 6)

                    Text("EŞ ANLAMLILAR")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(theme.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.12),
                            in: .capsule
                        )
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 8)

                ViewThatFits(in: .vertical) {
                    backSynonymsList
                    ScrollView {
                        backSynonymsList
                    }
                    .scrollIndicators(.hidden)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                        .font(.system(size: 12, weight: .bold))
                    Text("Ön yüze dönmek için dokun")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                }
                .foregroundStyle(ForestColor.textMuted)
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
                            alignment: .leading,
                            font: synonymFont,
                            accentColor: theme.hintAccent
                        )
                        .foregroundStyle(ForestColor.textPrimary)

                        Spacer(minLength: 8)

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
                    .padding(.vertical, card.backSynonyms.count == 1 ? 16 : 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface(for: colorScheme), in: .rect(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(synonym.word), seslendir")
            }
        }
    }

    private var synonymFont: Font {
        switch card.backSynonyms.count {
        case 1:
            return .system(size: 26, weight: .black, design: .rounded)
        case 2:
            return .system(size: 22, weight: .bold, design: .rounded)
        default:
            return .system(size: 19, weight: .bold, design: .rounded)
        }
    }

    @ViewBuilder
    private func cardShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(cardLipColor)
                        .offset(y: 5)

                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(theme.surfaceElevated(for: colorScheme))
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10),
                            radius: 16,
                            y: 8
                        )

                    if let tint = directionalTintColor {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(tint.opacity(0.08 * directionalStrength))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(cardBorderColor, lineWidth: 1.5)
                }
            }
            .padding(.bottom, 5)
    }

    private func swipeStamp(
        title: String,
        systemImage: String,
        color: Color,
        rotation: Double
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .black))
            Text(title)
                .font(.system(size: 12.5, weight: .black, design: .rounded))
                .tracking(0.6)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            colorScheme == .dark ? ForestColor.surfaceElevated.opacity(0.95) : Color.white.opacity(0.95),
            in: .rect(cornerRadius: 10, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color, lineWidth: 2)
        }
        .rotationEffect(.degrees(rotation))
    }
}

#Preview("Gündüz — Ön & Arka") {
    let group = SynonymGroup(terms: [
        SynonymTerm(raw: "cope with"),
        SynonymTerm(raw: "deal with"),
        SynonymTerm(raw: "handle (an issue)"),
    ])
    let card = FlashcardCard(group: group, frontTerm: group.terms[0])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        VStack(spacing: 16) {
            FlashcardDeckCardView(
                card: card,
                theme: LevelTheme.forLevel(1),
                isFlipped: false,
                swipeProgress: 0,
                onFlip: {},
                onSpeak: { _ in }
            )
            .frame(height: 280)

            FlashcardDeckCardView(
                card: card,
                theme: LevelTheme.forLevel(1),
                isFlipped: true,
                swipeProgress: 0.7,
                onFlip: {},
                onSpeak: { _ in }
            )
            .frame(height: 280)
        }
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let group = SynonymGroup(terms: [
        SynonymTerm(raw: "indispensable"),
        SynonymTerm(raw: "essential"),
    ])
    let card = FlashcardCard(group: group, frontTerm: group.terms[0])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardDeckCardView(
            card: card,
            theme: LevelTheme.forLevel(1),
            isFlipped: false,
            swipeProgress: -0.65,
            onFlip: {},
            onSpeak: { _ in }
        )
        .frame(height: 340)
        .padding()
    }
    .preferredColorScheme(.dark)
}
