import SwiftUI

struct AssistantMessageBubble: View {
    let message: AssistantMessage
    let theme: LevelTheme
    let showTranslateAction: Bool
    let canRegenerate: Bool
    let isGenerating: Bool
    let onSpeakTerm: (SynonymTerm) -> Void
    let onTranslate: (String) -> Void
    let onRegenerate: (UUID) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var renderedText: AttributedString

    init(
        message: AssistantMessage,
        theme: LevelTheme,
        showTranslateAction: Bool,
        canRegenerate: Bool = false,
        isGenerating: Bool = false,
        onSpeakTerm: @escaping (SynonymTerm) -> Void = { _ in },
        onTranslate: @escaping (String) -> Void,
        onRegenerate: @escaping (UUID) -> Void = { _ in }
    ) {
        self.message = message
        self.theme = theme
        self.showTranslateAction = showTranslateAction
        self.canRegenerate = canRegenerate
        self.isGenerating = isGenerating
        self.onSpeakTerm = onSpeakTerm
        self.onTranslate = onTranslate
        self.onRegenerate = onRegenerate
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
        return (showTranslateAction || message.isEnglishFallback) && !message.text.isEmpty
    }

    private var shouldShowRegenerateButton: Bool {
        guard !message.isStreaming, !message.isError else { return false }
        return canRegenerate && message.lookup != nil && !message.text.isEmpty
    }

    private var shouldShowFooter: Bool {
        !message.isStreaming && (message.isCached || shouldShowRegenerateButton || shouldShowTranslateButton)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .user {
                Spacer(minLength: 44)

                if let term = message.lookup?.term {
                    Button {
                        onSpeakTerm(term)
                    } label: {
                        Text(message.text)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(theme.gradient, in: .rect(cornerRadius: 18))
                            .contentShape(.rect(cornerRadius: 18))
                    }
                    .buttonStyle(
                        FlashcardWordButtonStyle(
                            isDragging: false,
                            pressedScale: 0.97,
                            pressedOpacity: 0.86
                        )
                    )
                    .accessibilityLabel(message.text)
                    .accessibilityHint("\(term.word) kelimesini seslendirmek için dokun")
                    .accessibilityInputLabels([term.word, "Kelimeyi seslendir"])
                } else {
                    Text(message.text)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(theme.gradient, in: .rect(cornerRadius: 18))
                }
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

                    if shouldShowFooter {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                footerItems
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                footerItems
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    message.isError ? ForestColor.errorSurface : theme.surfaceElevated(for: colorScheme),
                    in: .rect(cornerRadius: 18)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(
                            message.isError ? ForestColor.error.opacity(0.45) : theme.border(for: colorScheme),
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

    @ViewBuilder
    private var footerItems: some View {
        if message.isCached {
            HStack(spacing: 3) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("Kayıtlı")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
            }
            .foregroundStyle(ForestColor.textMuted)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Önbellekten anında getirildi")
        }

        if shouldShowRegenerateButton {
            Button("Yeniden oluştur", systemImage: "arrow.clockwise", action: triggerRegenerate)
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .foregroundStyle(ForestColor.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(theme.surface(for: colorScheme), in: .capsule)
                .overlay {
                    Capsule()
                        .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                }
                .buttonStyle(.plain)
                .disabled(isGenerating)
                .opacity(isGenerating ? 0.5 : 1)
                .accessibilityHint("Bu kelime için yapay zekadan yeni örnek cümleler ister")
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
            .background(theme.surface(for: colorScheme), in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
            }
            .buttonStyle(.plain)
        }
    }

    private func openTranslation() {
        onTranslate(translationTargetText)
    }

    private func triggerRegenerate() {
        onRegenerate(message.id)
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

#Preview("Sohbet Gündüz") {
    VStack(spacing: 12) {
        AssistantMessageBubble(
            message: AssistantMessage(
                role: .user,
                text: "\"indispensable\" ne demek?",
                lookupRawTerm: "indispensable"
            ),
            theme: LevelTheme.forLevel(1),
            showTranslateAction: false,
            onTranslate: { _ in }
        )
        AssistantMessageBubble(
            message: AssistantMessage(
                role: .assistant,
                text: "Clean water is indispensable for human survival.\n*(Temiz su insanın hayatta kalması için vazgeçilmezdir.)*\n\nCareful planning proved indispensable during the crisis.\n*(Dikkatli planlama kriz sırasında vazgeçilmez olduğunu kanıtladı.)*",
                isCached: true,
                lookupRawTerm: "indispensable"
            ),
            theme: LevelTheme.forLevel(1),
            showTranslateAction: false,
            canRegenerate: true,
            onTranslate: { _ in },
            onRegenerate: { _ in }
        )
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.light)
}

#Preview("Sohbet Gece") {
    VStack(spacing: 12) {
        AssistantMessageBubble(
            message: AssistantMessage(
                role: .user,
                text: "\"employ (staff)\" ne demek?",
                lookupRawTerm: "employ (staff)"
            ),
            theme: LevelTheme.forLevel(2),
            showTranslateAction: false,
            onTranslate: { _ in }
        )
        AssistantMessageBubble(
            message: AssistantMessage(
                role: .assistant,
                text: "The studio plans to employ two new designers this spring.\n*(Stüdyo bu bahar iki yeni tasarımcı işe almayı planlıyor.)*\n\nLocal factories employ hundreds of skilled technicians.\n*(Yerel fabrikalar yüzlerce nitelikli teknisyen çalıştırıyor.)*",
                isCached: true,
                lookupRawTerm: "employ (staff)"
            ),
            theme: LevelTheme.forLevel(2),
            showTranslateAction: false,
            canRegenerate: true,
            onTranslate: { _ in },
            onRegenerate: { _ in }
        )
    }
    .padding()
    .background(ForestColor.bgTop)
    .preferredColorScheme(.dark)
}
