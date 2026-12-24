import SwiftUI

struct AssistantButton: View {
    let theme: LevelTheme
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button("Kelime Asistanı", systemImage: "sparkles", action: action)
            .labelStyle(.iconOnly)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(theme.primary)
            .frame(width: 38, height: 38)
            .background(theme.surface(for: colorScheme), in: .circle)
            .overlay {
                Circle()
                    .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Cihaz içi kelime asistanını sağdan açar")
    }
}

#Preview("Gündüz") {
    AssistantButton(theme: LevelTheme.forLevel(1)) {}
        .padding()
        .preferredColorScheme(.light)
}

#Preview("Gece") {
    AssistantButton(theme: LevelTheme.forLevel(1)) {}
        .padding()
        .preferredColorScheme(.dark)
}
