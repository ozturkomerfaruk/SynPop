import SwiftUI

struct MatchTileButton: View {
    let term: SynonymTerm
    let theme: LevelTheme
    let isSelected: Bool
    let isWrong: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var wrongShakeCount = 0

    static let labelFont: Font = .system(size: 20, weight: .bold, design: .rounded)
    static let horizontalPadding: CGFloat = 16
    static let verticalPadding: CGFloat = 10
    static let bottomLipPadding: CGFloat = 4

    private let cornerRadius: CGFloat = 18

    var body: some View {
        Button(action: action) {
            TermLabelView(
                term: term,
                alignment: .center,
                font: Self.labelFont,
                accentColor: hintColor,
                compact: true
            )
            .padding(.horizontal, Self.horizontalPadding)
            .padding(.vertical, Self.verticalPadding)
            .background {
                ZStack {
                    // Subtle 3D tactile game-tile base lip with hardware-friendly shape shadow
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(lipColor)
                        .shadow(color: shadowColor, radius: isSelected ? 8 : 4, y: isSelected ? 3 : 2)
                        .offset(y: isSelected ? 1.5 : 3.5)

                    // Main tile face
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(surfaceStyle)
                        .overlay {
                            // Soft top bevel highlight for tactile game-piece depth
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(topHighlightGradient, lineWidth: 1)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(borderStyle, lineWidth: isSelected || isWrong ? 2 : 1.2)
                        }
                }
            }
            .foregroundStyle(textColor)
            .offset(y: isSelected ? 1.5 : 0)
            .scaleEffect(isSelected ? 1.04 : 1)
            .modifier(ShakeModifier(trigger: wrongShakeCount))
            .padding(.bottom, Self.bottomLipPadding)
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.18), value: isSelected)
        .animation(.snappy(duration: 0.16), value: isWrong)
        .onChange(of: isWrong) { _, nowWrong in
            if nowWrong {
                wrongShakeCount += 1
            }
        }
    }

    private var surfaceStyle: AnyShapeStyle {
        if isWrong {
            return AnyShapeStyle(ForestColor.errorSurface)
        }
        if isSelected {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [theme.primary, theme.secondary],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        return AnyShapeStyle(theme.surfaceElevated(for: colorScheme))
    }

    private var lipColor: Color {
        if isWrong {
            return ForestColor.error.opacity(0.65)
        }
        if isSelected {
            return theme.secondary.opacity(0.85)
        }
        return colorScheme == .dark
            ? theme.secondary.opacity(0.42)
            : theme.primary.opacity(0.26)
    }

    private var borderStyle: Color {
        if isWrong {
            return ForestColor.error
        }
        if isSelected {
            return theme.primary
        }
        return colorScheme == .dark
            ? theme.primary.opacity(0.38)
            : theme.primary.opacity(0.30)
    }

    private var topHighlightGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(isSelected ? 0.35 : (colorScheme == .dark ? 0.10 : 0.85)),
                Color.clear,
            ],
            startPoint: .top,
            endPoint: .center
        )
    }

    private var textColor: Color {
        if isWrong {
            return ForestColor.error
        }
        if isSelected {
            return .white
        }
        return ForestColor.textPrimary
    }

    private var shadowColor: Color {
        if isWrong {
            return ForestColor.error.opacity(0.26)
        }
        if isSelected {
            return theme.primary.opacity(colorScheme == .dark ? 0.38 : 0.28)
        }
        return theme.primary.opacity(colorScheme == .dark ? 0.22 : 0.10)
    }

    private var hintColor: Color {
        if isWrong {
            return ForestColor.error.opacity(0.85)
        }
        if isSelected {
            return Color.white.opacity(0.88)
        }
        return theme.hintAccent
    }
}

#Preview("Gündüz") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        VStack(spacing: 14) {
            MatchTileButton(term: SynonymTerm(raw: "contract (disease)"), theme: LevelTheme.forLevel(1), isSelected: false, isWrong: false) {}
            MatchTileButton(term: SynonymTerm(raw: "indispensable"), theme: LevelTheme.forLevel(1), isSelected: true, isWrong: false) {}
            MatchTileButton(term: SynonymTerm(raw: "intense"), theme: LevelTheme.forLevel(1), isSelected: false, isWrong: true) {}
        }
        .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        VStack(spacing: 14) {
            MatchTileButton(term: SynonymTerm(raw: "contract (disease)"), theme: LevelTheme.forLevel(1), isSelected: false, isWrong: false) {}
            MatchTileButton(term: SynonymTerm(raw: "indispensable"), theme: LevelTheme.forLevel(1), isSelected: true, isWrong: false) {}
            MatchTileButton(term: SynonymTerm(raw: "intense"), theme: LevelTheme.forLevel(1), isSelected: false, isWrong: true) {}
        }
        .padding()
    }
    .preferredColorScheme(.dark)
}
