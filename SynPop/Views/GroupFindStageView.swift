import SwiftUI

struct GroupFindStageView: View {
    let question: GroupFindQuestion
    let progressPosition: (current: Int, total: Int)?
    let theme: LevelTheme
    let isMistakeReview: Bool
    let selectedOptionIDs: Set<String>
    let wrongFlashIDs: Set<String>
    let isResolved: Bool
    let canSubmit: Bool
    let onToggleOption: (SynonymTerm) -> Void
    let onSubmit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDenseGrid: Bool {
        question.options.count >= 10
    }

    private var isCompactGrid: Bool {
        question.options.count >= 8
    }

    private var gridSpacing: CGFloat {
        if isDenseGrid { return 8 }
        if isCompactGrid { return 10 }
        return 12
    }

    private var gridColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: gridSpacing),
            GridItem(.flexible(), spacing: gridSpacing),
        ]
    }

    private var isShowingWrongFlash: Bool {
        !wrongFlashIDs.isEmpty
    }

    private var headerAccent: Color {
        if isResolved { return ForestColor.success }
        if isShowingWrongFlash { return ForestColor.error }
        return isMistakeReview ? ForestColor.warning : theme.primary
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.3.group.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(headerAccent)
                    .frame(width: 36, height: 36)
                    .background(headerAccent.opacity(colorScheme == .dark ? 0.22 : 0.14), in: .circle)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Eş anlamlı \(question.targetCount) kelimeyi seç")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textPrimary)
                        .monospacedDigit()

                    Text(subtitleText)
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(subtitleColor)
                        .monospacedDigit()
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

            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
                    ForEach(question.options) { term in
                        GroupFindOptionButton(
                            term: term,
                            theme: theme,
                            state: optionState(for: term),
                            isCompactGrid: isCompactGrid,
                            isDenseGrid: isDenseGrid
                        ) {
                            onToggleOption(term)
                        }
                    }
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(!isResolved)

            submitFooter
                .padding(.bottom, 6)
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.20),
            value: isResolved
        )
        .animation(
            reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.18),
            value: isShowingWrongFlash
        )
    }

    @ViewBuilder
    private var submitFooter: some View {
        if isResolved {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .bold))
                Text("Doğru! Grup Bulundu")
                    .font(.system(.headline, design: .rounded, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(ForestColor.success, in: .rect(cornerRadius: 16))
            .accessibilityLabel("Doğru, grup bulundu")
        } else if isShowingWrongFlash {
            HStack(spacing: 8) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 17, weight: .bold))
                Text("Hatalı — Tekrar Dene")
                    .font(.system(.headline, design: .rounded, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(ForestColor.error, in: .rect(cornerRadius: 16))
            .accessibilityLabel("Hatalı seçim, tekrar dene")
        } else {
            Button(action: onSubmit) {
                HStack(spacing: 8) {
                    if selectedOptionIDs.count == question.targetCount {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                    }
                    Text("Onayla (\(selectedOptionIDs.count)/\(question.targetCount))")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
            }
            .buttonStyle(ArcadeButtonStyle(theme: theme, cornerRadius: 16))
            .opacity(canSubmit ? 1 : 0.45)
            .disabled(!canSubmit)
            .accessibilityLabel("Seçimi onayla, \(question.targetCount) kelimeden \(selectedOptionIDs.count) tanesi seçili")
            .accessibilityHint(canSubmit ? "Seçtiğin kelimelerin aynı grupta olup olmadığını kontrol eder" : "Onaylamak için en az 2 kelime seç")
        }
    }

    private var subtitleText: String {
        if isResolved {
            return "Tüm eş anlamlılar eksiksiz seçildi"
        }
        if isShowingWrongFlash {
            return "Seçim sıfırlandı, grubu yeniden seç"
        }
        return "\(question.options.count) kelimeden aynı gruptakileri işaretle"
    }

    private var subtitleColor: Color {
        if isResolved { return ForestColor.success }
        if isShowingWrongFlash { return ForestColor.error }
        return ForestColor.textSecondary
    }

    private func optionState(for term: SynonymTerm) -> GroupFindOptionState {
        if isResolved {
            return question.targetTermIDs.contains(term.id) ? .correct : .dimmedDistractor
        }
        if wrongFlashIDs.contains(term.id) {
            return .wrong
        }
        if selectedOptionIDs.contains(term.id) {
            return .selected
        }
        return .idle
    }
}

#Preview("6 Buton (3+3) Gündüz") {
    let theme = LevelTheme.forEtap(1)
    let group = SynonymGroup(terms: [
        SynonymTerm(raw: "deduce"),
        SynonymTerm(raw: "infer"),
        SynonymTerm(raw: "conclude (by reasoning)"),
    ])
    let options = [
        SynonymTerm(raw: "deduce"),
        SynonymTerm(raw: "accord (formal)"),
        SynonymTerm(raw: "infer"),
        SynonymTerm(raw: "heir (to a title)"),
        SynonymTerm(raw: "conclude (by reasoning)"),
        SynonymTerm(raw: "trial (scientific)"),
    ]
    ZStack {
        SynPopBackground(theme: theme)
        GroupFindStageView(
            question: GroupFindQuestion(group: group, options: options),
            progressPosition: (2, 13),
            theme: theme,
            isMistakeReview: false,
            selectedOptionIDs: [SynonymTerm(raw: "deduce").id, SynonymTerm(raw: "infer").id],
            wrongFlashIDs: [],
            isResolved: false,
            canSubmit: true,
            onToggleOption: { _ in },
            onSubmit: {}
        )
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("12 Buton (6+6) Gece") {
    let theme = LevelTheme.forEtap(2)
    let group = SynonymGroup(terms: [
        SynonymTerm(raw: "debunk"),
        SynonymTerm(raw: "refute"),
        SynonymTerm(raw: "disprove"),
        SynonymTerm(raw: "discredit (a claim)"),
        SynonymTerm(raw: "invalidate"),
        SynonymTerm(raw: "rebut"),
    ])
    let distractors = [
        SynonymTerm(raw: "accord (formal)"),
        SynonymTerm(raw: "heir (to a title)"),
        SynonymTerm(raw: "trial (scientific)"),
        SynonymTerm(raw: "illusion (mental)"),
        SynonymTerm(raw: "expansive (in area)"),
        SynonymTerm(raw: "prevalent"),
    ]
    ZStack {
        SynPopBackground(theme: theme)
        GroupFindStageView(
            question: GroupFindQuestion(group: group, options: group.terms + distractors),
            progressPosition: (1, 13),
            theme: theme,
            isMistakeReview: false,
            selectedOptionIDs: [SynonymTerm(raw: "debunk").id, SynonymTerm(raw: "refute").id],
            wrongFlashIDs: [],
            isResolved: false,
            canSubmit: true,
            onToggleOption: { _ in },
            onSubmit: {}
        )
        .padding()
    }
    .preferredColorScheme(.dark)
}

#Preview("Çözüldü") {
    let theme = LevelTheme.forEtap(3)
    let group = SynonymGroup(terms: [
        SynonymTerm(raw: "exhaustive (in depth)"),
        SynonymTerm(raw: "thorough"),
    ])
    let options = [
        SynonymTerm(raw: "exhaustive (in depth)"),
        SynonymTerm(raw: "rival (competitor)"),
        SynonymTerm(raw: "thorough"),
        SynonymTerm(raw: "pact"),
    ]
    ZStack {
        SynPopBackground(theme: theme)
        GroupFindStageView(
            question: GroupFindQuestion(group: group, options: options),
            progressPosition: (5, 13),
            theme: theme,
            isMistakeReview: false,
            selectedOptionIDs: Set(group.terms.map(\.id)),
            wrongFlashIDs: [],
            isResolved: true,
            canSubmit: false,
            onToggleOption: { _ in },
            onSubmit: {}
        )
        .padding()
    }
    .preferredColorScheme(.light)
}
