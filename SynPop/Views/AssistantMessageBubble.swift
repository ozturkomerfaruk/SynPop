import SwiftUI

struct AssistantMessageBubble: View {
    let message: AssistantMessage
    let theme: LevelTheme
    let showTranslateAction: Bool
    let onTranslate: (String) -> Void

    @State private var renderedText: AttributedString

    init(
        message: AssistantMessage,
        theme: LevelTheme,
        showTranslateAction: Bool,
        onTranslate: @escaping (String) -> Void
    ) {
        self.message = message
        self.theme = theme
        self.showTranslateAction = showTranslateAction
        self.onTranslate = onTranslate
        _renderedText = State(initialValue: Self.parseMarkdown(message.text))
    }

    private var translationTargetText: String {
        if message.isError, let query = message.fallbackQuery, !query.isEmpty {
            return query
        }
        return message.text
    }

    private var shouldShowTranslateButton: Bool {
        guard !message.isStreaming else { return false }
        if message.isError {
            return message.fallbackQuery?.isEmpty == false
        }
        return showTranslateAction && !message.text.isEmpty
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .user {
                Spacer(minLength: 44)

                Text(message.text)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(theme.gradient, in: .rect(cornerRadius: 18))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if message.isStreaming && message.text.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.primary)
                            Text("Düşünüyor...")
                                .font(.system(.subheadline, design: .rounded, weight: .medium))
                                .foregroundStyle(ForestColor.textSecondary)
                        }
                    } else {
                        Text(renderedText)
                            .font(.system(.subheadline, design: .rounded, weight: .medium))
                            .foregroundStyle(message.isError ? ForestColor.error : ForestColor.textPrimary)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }

                    if shouldShowTranslateButton {
                        Button(
                            message.isError ? "Çevrimdışı Çevir" : "Türkçeye Çevir",
                            systemImage: "translate",
                            action: openTranslation
                        )
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(ForestColor.surface, in: .capsule)
                        .overlay {
                            Capsule()
                                .strokeBorder(ForestColor.border, lineWidth: 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    message.isError ? ForestColor.errorSurface : ForestColor.surfaceElevated,
                    in: .rect(cornerRadius: 18)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(
                            message.isError ? ForestColor.error.opacity(0.45) : ForestColor.border,
                            lineWidth: 1
                        )
                }

                Spacer(minLength: 24)
            }
        }
        .onChange(of: message.text) { _, newText in
            renderedText = Self.parseMarkdown(newText)
        }
    }

    private func openTranslation() {
        onTranslate(translationTargetText)
    }

    private static func parseMarkdown(_ text: String) -> AttributedString {
        guard !text.isEmpty else { return AttributedString() }
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: text, options: options))
            ?? AttributedString(text)
    }
}

#Preview("Sohbet") {
    VStack(spacing: 12) {
        AssistantMessageBubble(
            message: AssistantMessage(role: .user, text: "\"indispensable\" ne demek?"),
            theme: LevelTheme.forLevel(1),
            showTranslateAction: false,
            onTranslate: { _ in }
        )
        AssistantMessageBubble(
            message: AssistantMessage(
                role: .assistant,
                text: "**Anlamı:** Vazgeçilmez, olmazsa olmaz (sıfat).\n\n**Örnek:** *Clean water is indispensable for life.*\n*(Temiz su yaşam için vazgeçilmezdir.)*"
            ),
            theme: LevelTheme.forLevel(1),
            showTranslateAction: false,
            onTranslate: { _ in }
        )
    }
    .padding()
    .background(ForestColor.bgTop)
}
