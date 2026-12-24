import SwiftUI

struct QuizOptionButton: View {
    let letter: String
    let term: SynonymTerm
    let theme: LevelTheme
    let isCorrect: Bool
    let isWrong: Bool
    let isDisabled: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var wrongShakeCount = 0

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(letter)
                    .font(.system(.subheadline, design: .rounded, weight: .black))
                    .foregroundStyle(badgeForeground)
                    .frame(width: 28, height: 28)
                    .background(badgeBackground, in: .rect(cornerRadius: 8))

                TermLabelView(
                    term: term,
                    alignment: .leading,
                    font: .system(size: 17.5, weight: .semibold, design: .rounded),
                    accentColor: hintColor,
                    compact: true
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if isCorrect {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(ForestColor.success)
                } else if isWrong {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(ForestColor.error)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .background(surfaceColor, in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(borderColor, lineWidth: isCorrect || isWrong ? 1.6 : 1)
            }
            .foregroundStyle(isWrong ? ForestColor.textMuted : ForestColor.textPrimary)
            .opacity(isWrong ? 0.65 : 1)
            .modifier(ShakeModifier(trigger: wrongShakeCount))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .animation(.snappy(duration: 0.2), value: isCorrect)
        .animation(.snappy(duration: 0.18), value: isWrong)
        .onChange(of: isWrong) { _, nowWrong in
            if nowWrong {
                wrongShakeCount += 1
            }
        }
    }

    private var surfaceColor: Color {
        if isCorrect {
            return ForestColor.successSurface
        }
        if isWrong {
            return ForestColor.errorSurface
        }
        return theme.surface(for: colorScheme)
    }

    private var borderColor: Color {
        if isCorrect {
            return ForestColor.success
        }
        if isWrong {
            return ForestColor.error.opacity(0.8)
        }
        return theme.border(for: colorScheme)
    }

    private var badgeBackground: Color {
        if isCorrect {
            return ForestColor.success
        }
        if isWrong {
            return ForestColor.error.opacity(0.22)
        }
        return theme.primary.opacity(0.14)
    }

    private var badgeForeground: Color {
        if isCorrect {
            return .white
        }
        if isWrong {
            return ForestColor.error
        }
        return theme.primary
    }

    private var hintColor: Color {
        if isCorrect {
            return ForestColor.success
        }
        if isWrong {
            return ForestColor.error.opacity(0.75)
        }
        return theme.hintAccent
    }
}

#Preview {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(2))
        VStack(spacing: 8) {
            QuizOptionButton(letter: "A", term: SynonymTerm(raw: "catch (disease)"), theme: LevelTheme.forLevel(2), isCorrect: false, isWrong: false, isDisabled: false) {}
            QuizOptionButton(letter: "B", term: SynonymTerm(raw: "essential"), theme: LevelTheme.forLevel(2), isCorrect: true, isWrong: false, isDisabled: true) {}
            QuizOptionButton(letter: "C", term: SynonymTerm(raw: "scant"), theme: LevelTheme.forLevel(2), isCorrect: false, isWrong: true, isDisabled: true) {}
        }
        .padding()
    }
}
