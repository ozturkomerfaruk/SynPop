import SwiftUI

struct OddOneOutStageView: View {
    let question: OddOneOutQuestion
    let progressPosition: (current: Int, total: Int)?
    let theme: LevelTheme
    let isMistakeReview: Bool
    let resolvedOddID: String?
    let wrongCardIDs: Set<String>
    let onSelect: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "scope")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(headerAccent)
                    .frame(width: 36, height: 36)
                    .background(headerAccent.opacity(colorScheme == .dark ? 0.22 : 0.14), in: .circle)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Eş anlamlı olmayanı seç")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textPrimary)

                    Text("2'si eş anlamlı, 1'i farklı")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(ForestColor.textSecondary)
                }

                Spacer(minLength: 8)

                if let progressPosition {
                    Text("\(progressPosition.current)/\(progressPosition.total)")
                        .font(.system(.caption, design: .rounded, weight: .heavy))
                        .foregroundStyle(headerAccent)
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(headerAccent.opacity(colorScheme == .dark ? 0.22 : 0.14), in: .capsule)
                        .accessibilityLabel("\(progressPosition.total) sorudan \(progressPosition.current).")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(theme.surfaceElevated(for: colorScheme))
                    .shadow(
                        color: theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.08),
                        radius: 8,
                        y: 3
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(headerAccent.opacity(0.36), lineWidth: 1.2)
                    }
            }

            VStack(spacing: 12) {
                ForEach(question.cards.enumerated(), id: \.element.id) { index, term in
                    let state = cardState(for: term)
                    OddOneOutCardButton(
                        indexNumber: index + 1,
                        term: term,
                        theme: theme,
                        state: state,
                        isDisabled: state == .wrong
                    ) {
                        onSelect(term)
                    }
                }
            }
            .allowsHitTesting(resolvedOddID == nil)
        }
    }

    private var headerAccent: Color {
        isMistakeReview ? ForestColor.warning : theme.primary
    }

    private func cardState(for term: SynonymTerm) -> OddOneOutCardState {
        if resolvedOddID != nil {
            return term.id == question.oddTerm.id ? .eliminatedOdd : .revealedSynonym
        }
        if wrongCardIDs.contains(term.id) {
            return .wrong
        }
        return .idle
    }
}

#Preview("Gündüz") {
    let theme = LevelTheme.forEtap(1)
    ZStack {
        SynPopBackground(theme: theme)
        OddOneOutStageView(
            question: OddOneOutQuestion(
                groupID: "demo",
                synonymFirst: SynonymTerm(raw: "indispensable"),
                synonymSecond: SynonymTerm(raw: "essential"),
                oddTerm: SynonymTerm(raw: "meager"),
                cards: [
                    SynonymTerm(raw: "indispensable"),
                    SynonymTerm(raw: "meager"),
                    SynonymTerm(raw: "essential"),
                ]
            ),
            progressPosition: (4, 10),
            theme: theme,
            isMistakeReview: false,
            resolvedOddID: nil,
            wrongCardIDs: []
        ) { _ in }
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let theme = LevelTheme.forEtap(2)
    ZStack {
        SynPopBackground(theme: theme)
        OddOneOutStageView(
            question: OddOneOutQuestion(
                groupID: "demo",
                synonymFirst: SynonymTerm(raw: "contract (disease)"),
                synonymSecond: SynonymTerm(raw: "catch (disease)"),
                oddTerm: SynonymTerm(raw: "elusive"),
                cards: [
                    SynonymTerm(raw: "contract (disease)"),
                    SynonymTerm(raw: "elusive"),
                    SynonymTerm(raw: "catch (disease)"),
                ]
            ),
            progressPosition: (7, 10),
            theme: theme,
            isMistakeReview: false,
            resolvedOddID: nil,
            wrongCardIDs: []
        ) { _ in }
        .padding()
    }
    .preferredColorScheme(.dark)
}

#Preview("Çözüldü") {
    let oddTerm = SynonymTerm(raw: "meager")
    let theme = LevelTheme.forEtap(3)
    ZStack {
        SynPopBackground(theme: theme)
        OddOneOutStageView(
            question: OddOneOutQuestion(
                groupID: "demo",
                synonymFirst: SynonymTerm(raw: "indispensable"),
                synonymSecond: SynonymTerm(raw: "essential"),
                oddTerm: oddTerm,
                cards: [
                    SynonymTerm(raw: "indispensable"),
                    oddTerm,
                    SynonymTerm(raw: "essential"),
                ]
            ),
            progressPosition: (5, 10),
            theme: theme,
            isMistakeReview: false,
            resolvedOddID: oddTerm.id,
            wrongCardIDs: []
        ) { _ in }
        .padding()
    }
    .preferredColorScheme(.light)
}
