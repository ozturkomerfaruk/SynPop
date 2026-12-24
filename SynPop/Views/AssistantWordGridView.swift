import SwiftUI

struct AssistantWordGridView: View {
    let terms: [SynonymTerm]
    let theme: LevelTheme
    let isDisabled: Bool
    let onSelectTerm: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        WordFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(terms) { term in
                Button {
                    onSelectTerm(term)
                } label: {
                    HStack(spacing: 4) {
                        Text(term.word)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(ForestColor.textPrimary)

                        if let hint = term.hint {
                            Text("(\(hint))")
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .foregroundStyle(theme.primary)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(theme.surfaceElevated(for: colorScheme), in: .capsule)
                    .overlay {
                        Capsule()
                            .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                .opacity(isDisabled ? 0.55 : 1)
            }
        }
    }
}

#Preview("Kelime Izgarası") {
    AssistantWordGridView(
        terms: [
            SynonymTerm(raw: "hire"),
            SynonymTerm(raw: "be apt to"),
            SynonymTerm(raw: "regarding"),
            SynonymTerm(raw: "potion"),
            SynonymTerm(raw: "withhold"),
            SynonymTerm(raw: "employ (a method)"),
            SynonymTerm(raw: "sanitation"),
            SynonymTerm(raw: "indispensable"),
        ],
        theme: LevelTheme.forLevel(1),
        isDisabled: false,
        onSelectTerm: { _ in }
    )
    .padding()
    .background(ForestColor.bgTop)
}
