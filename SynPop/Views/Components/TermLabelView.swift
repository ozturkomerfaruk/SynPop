import SwiftUI

struct TermLabelView: View {
    let term: SynonymTerm
    let alignment: HorizontalAlignment
    let font: Font
    let accentColor: Color
    let compact: Bool

    init(
        term: SynonymTerm,
        alignment: HorizontalAlignment = .center,
        font: Font = .system(.headline, design: .rounded, weight: .bold),
        accentColor: Color = ForestColor.sage,
        compact: Bool = false
    ) {
        self.term = term
        self.alignment = alignment
        self.font = font
        self.accentColor = accentColor
        self.compact = compact
    }

    var body: some View {
        VStack(alignment: alignment, spacing: compact ? 1 : 3) {
            Text(term.word)
                .font(font)
                .multilineTextAlignment(alignment == .leading ? .leading : .center)
                .lineLimit(2)
                .minimumScaleFactor(0.76)

            if let hint = term.hint {
                if compact {
                    Text(hint)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text(hint)
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.14), in: .capsule)
                }
            }
        }
    }
}

#Preview {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        VStack(spacing: 16) {
            TermLabelView(term: SynonymTerm(raw: "contract (disease)"))
                .foregroundStyle(ForestColor.textPrimary)
            TermLabelView(term: SynonymTerm(raw: "contract (disease)"), compact: true)
                .foregroundStyle(ForestColor.textPrimary)
            TermLabelView(term: SynonymTerm(raw: "indispensable"), compact: true)
                .foregroundStyle(ForestColor.textPrimary)
        }
    }
}
