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
            WordFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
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
                                    .foregroundStyle(theme.hintAccent)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(theme.surface(for: colorScheme), in: .capsule)
                        .overlay {
                            Capsule()
                                .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(term.word), seslendir")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onToggle) {
                Image(systemName: isInBasket ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(isInBasket ? ForestColor.success : ForestColor.error)
                    .frame(width: 34, height: 34)
                    .background(
                        isInBasket ? ForestColor.successSurface : ForestColor.errorSurface,
                        in: .circle
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isInBasket ? "Biliyorum olarak işaretle, sepetten çıkar" : "Bilmediklerim sepetine ekle")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.surfaceElevated(for: colorScheme))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isInBasket
                                ? ForestColor.error.opacity(colorScheme == .dark ? 0.34 : 0.22)
                                : theme.border(for: colorScheme),
                            lineWidth: 1
                        )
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
                    SynonymTerm(raw: "cope with"),
                    SynonymTerm(raw: "deal with"),
                    SynonymTerm(raw: "handle (an issue)"),
                ]),
                isInBasket: true,
                theme: LevelTheme.forLevel(1),
                onToggle: {},
                onSpeak: { _ in }
            )
            FlashcardBasketGroupRow(
                group: SynonymGroup(terms: [
                    SynonymTerm(raw: "indispensable"),
                    SynonymTerm(raw: "essential"),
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
