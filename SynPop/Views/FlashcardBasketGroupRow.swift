import SwiftUI

struct FlashcardBasketGroupRow: View {
    let group: SynonymGroup
    let isInBasket: Bool
    let theme: LevelTheme
    let onToggle: () -> Void
    let onSpeak: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            WordFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                ForEach(group.terms) { term in
                    Button {
                        onSpeak(term)
                    } label: {
                        HStack(spacing: 4) {
                            Text(term.word)
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(ForestColor.textPrimary)

                            if let hint = term.hint {
                                Text("(\(hint))")
                                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                                    .foregroundStyle(ForestColor.textMuted)
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(theme.surfaceMuted(for: colorScheme), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(term.word), seslendir")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onToggle) {
                Image(systemName: isInBasket ? "xmark" : "plus")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(isInBasket ? ForestColor.textMuted : theme.primary)
                    .frame(width: 30, height: 30)
                    .background(
                        isInBasket
                            ? theme.surfaceMuted(for: colorScheme)
                            : theme.primary.opacity(colorScheme == .dark ? 0.18 : 0.12),
                        in: .circle
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isInBasket ? "Bildiğim olarak işaretle" : "Çalışılacaklara ekle")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.surfaceElevated(for: colorScheme))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(theme.border(for: colorScheme).opacity(0.85), lineWidth: 1)
                }
        }
    }
}

#Preview("Gündüz") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        VStack(spacing: 10) {
            FlashcardBasketGroupRow(
                group: SynonymGroup(terms: [
                    SynonymTerm(raw: "indispensable"),
                    SynonymTerm(raw: "essential"),
                ]),
                isInBasket: true,
                theme: LevelTheme.forLevel(1),
                onToggle: {},
                onSpeak: { _ in }
            )
            FlashcardBasketGroupRow(
                group: SynonymGroup(terms: [
                    SynonymTerm(raw: "cope with"),
                    SynonymTerm(raw: "deal with"),
                    SynonymTerm(raw: "handle (an issue)"),
                    SynonymTerm(raw: "manage (a difficulty)"),
                ]),
                isInBasket: true,
                theme: LevelTheme.forLevel(1),
                onToggle: {},
                onSpeak: { _ in }
            )
            FlashcardBasketGroupRow(
                group: SynonymGroup(terms: [
                    SynonymTerm(raw: "employ (a method)"),
                    SynonymTerm(raw: "use"),
                ]),
                isInBasket: false,
                theme: LevelTheme.forLevel(1),
                onToggle: {},
                onSpeak: { _ in }
            )
        }
        .padding()
    }
    .preferredColorScheme(.light)
}
