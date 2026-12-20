import SwiftUI

struct QuizStageView: View {
    let question: QuizQuestion
    let theme: LevelTheme
    let selectedCorrectID: String?
    let selectedWrongIDs: Set<String>
    let isSpeaking: Bool
    let isInteractionLocked: Bool
    let onSpeak: () -> Void
    let onSelect: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme
    private let optionLetters = ["A", "B", "C", "D"]

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Text("Eş anlamlısını seç")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primary)
                    .padding(.horizontal, 36)

                TermLabelView(
                    term: question.prompt,
                    alignment: .center,
                    font: .system(size: 27, weight: .bold, design: .rounded),
                    accentColor: ForestColor.sage
                )
                .foregroundStyle(ForestColor.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .padding(.horizontal, 16)
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .fill(ForestColor.surfaceElevated)
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.05),
                        radius: 8,
                        y: 3
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(theme.primary.opacity(0.35), lineWidth: 1.2)
                    }
            }
            .overlay(alignment: .topTrailing) {
                Button("Kelimeyi seslendir", systemImage: "speaker.wave.2.fill", action: onSpeak)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(isSpeaking ? theme.primary : ForestColor.textSecondary)
                    .symbolEffect(.variableColor.iterative, isActive: isSpeaking)
                    .frame(width: 32, height: 32)
                    .background(
                        isSpeaking ? theme.primary.opacity(0.14) : ForestColor.surface,
                        in: .circle
                    )
                    .overlay {
                        Circle()
                            .strokeBorder(
                                isSpeaking ? theme.primary.opacity(0.55) : ForestColor.border,
                                lineWidth: 1
                            )
                    }
                    .padding(6)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isInteractionLocked && selectedCorrectID == nil)
                    .padding(4)
            }

            VStack(spacing: 8) {
                ForEach(question.options.enumerated(), id: \.element.id) { index, option in
                    let isCorrect = selectedCorrectID == option.id
                    let isWrong = selectedWrongIDs.contains(option.id)
                    let letter = optionLetters.indices.contains(index) ? optionLetters[index] : "•"

                    QuizOptionButton(
                        letter: letter,
                        term: option,
                        theme: theme,
                        isCorrect: isCorrect,
                        isWrong: isWrong,
                        isDisabled: isWrong
                    ) {
                        onSelect(option)
                    }
                }
            }
            .allowsHitTesting(!isInteractionLocked && selectedCorrectID == nil)
        }
    }
}

#Preview("Gündüz") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        QuizStageView(
            question: QuizQuestion(
                groupID: "demo",
                prompt: SynonymTerm(raw: "contract (disease)"),
                correctAnswer: SynonymTerm(raw: "catch (disease)"),
                options: [
                    SynonymTerm(raw: "catch (disease)"),
                    SynonymTerm(raw: "essential"),
                    SynonymTerm(raw: "bring about"),
                    SynonymTerm(raw: "scant"),
                ]
            ),
            theme: LevelTheme.forLevel(1),
            selectedCorrectID: nil,
            selectedWrongIDs: [],
            isSpeaking: false,
            isInteractionLocked: false,
            onSpeak: {}
        ) { _ in }
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        QuizStageView(
            question: QuizQuestion(
                groupID: "demo",
                prompt: SynonymTerm(raw: "contract (disease)"),
                correctAnswer: SynonymTerm(raw: "catch (disease)"),
                options: [
                    SynonymTerm(raw: "catch (disease)"),
                    SynonymTerm(raw: "essential"),
                    SynonymTerm(raw: "bring about"),
                    SynonymTerm(raw: "scant"),
                ]
            ),
            theme: LevelTheme.forLevel(1),
            selectedCorrectID: nil,
            selectedWrongIDs: [],
            isSpeaking: true,
            isInteractionLocked: true,
            onSpeak: {}
        ) { _ in }
        .padding()
    }
    .preferredColorScheme(.dark)
}
