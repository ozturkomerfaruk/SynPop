import SwiftUI

struct ArcadeButtonStyle: ButtonStyle {
    let primary: Color
    let secondary: Color
    let cornerRadius: CGFloat

    init(
        theme: LevelTheme,
        cornerRadius: CGFloat = 14
    ) {
        self.primary = theme.primary
        self.secondary = theme.secondary
        self.cornerRadius = cornerRadius
    }

    init(
        primary: Color,
        secondary: Color,
        cornerRadius: CGFloat = 14
    ) {
        self.primary = primary
        self.secondary = secondary
        self.cornerRadius = cornerRadius
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .font(.system(.headline, design: .rounded, weight: .bold))
            .background {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(
                        LinearGradient(
                            colors: [primary, secondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .shadow(color: primary.opacity(configuration.isPressed ? 0.12 : 0.24), radius: 10, y: 4)
            .animation(.snappy(duration: 0.14), value: configuration.isPressed)
    }
}
