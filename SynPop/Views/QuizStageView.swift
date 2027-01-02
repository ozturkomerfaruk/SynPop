import SwiftUI

struct QuizStageView: View {
    let question: QuizQuestion
    let progressPosition: (current: Int, total: Int)?
    let theme: LevelTheme
    let selectedCorrectID: String?
    let selectedWrongIDs: Set<String>
    let isSpeaking: Bool
    let onSpeak: () -> Void
    let onSelect: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme
    private let optionLetters = ["A", "B", "C", "D"]

    var body: some View {
        VStack(spacing: 14) {
            Button(action: onSpeak) {
                VStack(spacing: 2) {
                    HStack(spacing: 8) {
                        Group {
                            if let progressPosition {
                                Text("\(progressPosition.current)/\(progressPosition.total)")
                                    .font(.system(.caption, design: .rounded, weight: .heavy))
                                    .foregroundStyle(theme.primary)
                                    .monospacedDigit()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        theme.primary.opacity(colorScheme == .dark ? 0.22 : 0.14),
                                        in: .capsule
                                    )
                                    .fixedSize(horizontal: true, vertical: false)
                            } else {
                                Color.clear
                                    .frame(width: 38, height: 1)
                            }
                        }
                        .frame(minWidth: 38, alignment: .leading)

                        Text("Eş anlamlısını seç")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.primary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)

                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(isSpeaking ? theme.primary : ForestColor.textSecondary)
                            .symbolEffect(.variableColor.iterative, isActive: isSpeaking)
                            .frame(width: 32, height: 32)
                            .background(
                                isSpeaking ? theme.primary.opacity(0.14) : theme.surface(for: colorScheme),
                                in: .circle
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        isSpeaking ? theme.primary.opacity(0.55) : theme.border(for: colorScheme),
                                        lineWidth: 1
                                    )
                            }
                            .padding(6)
                            .accessibilityHidden(true)
                    }
                    .padding(.top, 6)
                    .padding(.leading, 12)
                    .padding(.trailing, 6)

                    TermLabelView(
                        term: question.prompt,
                        alignment: .center,
                        font: .system(size: 27, weight: .bold, design: .rounded),
                        accentColor: theme.hintAccent
                    )
                    .foregroundStyle(ForestColor.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)
                }
                .frame(maxWidth: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(theme.surfaceElevated(for: colorScheme))
                        .shadow(
                            color: theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.08),
                            radius: 8,
                            y: 3
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 18)
                                .strokeBorder(theme.primary.opacity(0.38), lineWidth: 1.2)
                        }
                }
                .contentShape(.rect(cornerRadius: 18))
            }
            .buttonStyle(
                FlashcardWordButtonStyle(
                    isDragging: false,
                    pressedScale: 0.985,
                    pressedOpacity: 0.90
                )
            )
            .allowsHitTesting(selectedCorrectID == nil)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(promptCardAccessibilityLabel)
            .accessibilityHint("Kelimeyi seslendirmek için dokun")
            .accessibilityInputLabels([question.prompt.word, "Kelimeyi seslendir"])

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
            .allowsHitTesting(selectedCorrectID == nil)
        }
    }

    private var promptCardAccessibilityLabel: String {
        var parts: [String] = []
        if let progressPosition {
            parts.append("\(progressPosition.total) sorudan \(progressPosition.current).")
        }
        parts.append("Eş anlamlısını seç")
        if let hint = question.prompt.hint {
            parts.append("\(question.prompt.word), \(hint)")
        } else {
            parts.append(question.prompt.word)
        }
        return parts.joined(separator: ", ")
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
            progressPosition: (3, 10),
            theme: LevelTheme.forLevel(1),
            selectedCorrectID: nil,
            selectedWrongIDs: [],
            isSpeaking: false,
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
            progressPosition: (7, 10),
            theme: LevelTheme.forLevel(1),
            selectedCorrectID: nil,
            selectedWrongIDs: [],
            isSpeaking: true,
            onSpeak: {}
        ) { _ in }
        .padding()
    }
    .preferredColorScheme(.dark)
}
