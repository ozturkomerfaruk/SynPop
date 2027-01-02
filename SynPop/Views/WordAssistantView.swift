import SwiftUI
import Translation

struct WordAssistantView: View {
    let assistant: WordAssistantModel
    let context: AssistantContext
    var dismissKeyboardTrigger = 0
    var onSpeakTerm: (SynonymTerm) -> Void = { _ in }
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var isInputFocused: Bool
    @State private var draftText = ""
    @State private var sendFeedbackTrigger = 0
    @State private var fallbackTranslationText = ""
    @State private var isShowingFallbackTranslation = false
    @State private var lastAutoScrollDate: Date = .distantPast

    private let bottomAnchorID = "assistant-chat-bottom"

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(context.levelTitle ?? "Kelime Asistanı")
                    .font(.system(.headline, design: .rounded, weight: .black))
                    .foregroundStyle(ForestColor.textPrimary)

                Spacer()

                if !assistant.messages.isEmpty {
                    Button("Sohbeti Temizle", systemImage: "arrow.counterclockwise", action: resetChat)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ForestColor.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(context.theme.surface(for: colorScheme), in: .circle)
                        .overlay {
                            Circle()
                                .strokeBorder(context.theme.border(for: colorScheme), lineWidth: 1)
                        }
                        .buttonStyle(.plain)
                }

                Button("Kapat", systemImage: "xmark", action: closeDrawer)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ForestColor.textPrimary)
                    .frame(width: 34, height: 34)
                    .background(context.theme.surface(for: colorScheme), in: .circle)
                    .overlay {
                        Circle()
                            .strokeBorder(context.theme.border(for: colorScheme), lineWidth: 1)
                    }
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .contentShape(.rect)
            .onTapGesture(perform: dismissKeyboard)

            Divider()
                .overlay(context.theme.border(for: colorScheme))

            if !assistant.availability.isReady {
                HStack(spacing: 8) {
                    Image(systemName: assistant.availability.systemImage)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ForestColor.warning)

                    Text("\(assistant.availability.title) · Çevrimdışı çeviri aktif")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(ForestColor.textPrimary)
                        .lineLimit(1)

                    Spacer()

                    Button("Yenile", systemImage: "arrow.clockwise", action: retryAvailability)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(context.theme.primary)
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(ForestColor.warningSurface)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !context.visibleTerms.isEmpty {
                            AssistantWordGridView(
                                terms: context.visibleTerms,
                                theme: context.theme,
                                isDisabled: assistant.isGenerating,
                                onSelectTerm: selectTerm
                            )
                        }

                        if !context.visibleTerms.isEmpty && !assistant.messages.isEmpty {
                            Divider()
                                .overlay(context.theme.border(for: colorScheme))
                        }

                        if !assistant.messages.isEmpty {
                            LazyVStack(spacing: 12) {
                                ForEach(assistant.messages) { message in
                                    AssistantMessageBubble(
                                        message: message,
                                        theme: context.theme,
                                        showTranslateAction: assistant.usesEnglishFallbackMode,
                                        canRegenerate: assistant.availability.isReady,
                                        isGenerating: assistant.isGenerating,
                                        onSpeakTerm: speakMessageTerm,
                                        onTranslate: openTranslation,
                                        onRegenerate: regenerateMessage
                                    )
                                }
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(bottomAnchorID)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .contentShape(.rect)
                .onTapGesture(perform: dismissKeyboard)
                .onChange(of: assistant.messages.count) { _, newCount in
                    guard newCount > 0 else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(bottomAnchorID, anchor: .bottom)
                    }
                }
                .onChange(of: assistant.messages.last?.text) { _, newText in
                    guard let newText, !newText.isEmpty else { return }
                    let now = Date.now
                    guard now.timeIntervalSince(lastAutoScrollDate) >= 0.18 || !assistant.isGenerating else {
                        return
                    }
                    lastAutoScrollDate = now
                    proxy.scrollTo(bottomAnchorID, anchor: .bottom)
                }
                .onChange(of: isInputFocused) { _, focused in
                    guard focused, !assistant.messages.isEmpty else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(bottomAnchorID, anchor: .bottom)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                AssistantComposerBar(
                    text: $draftText,
                    theme: context.theme,
                    isGenerating: assistant.isGenerating,
                    isInputFocused: $isInputFocused,
                    onSend: sendDraft,
                    onStop: stopGenerating
                )
            }
        }
        .background(
            LinearGradient(
                colors: [
                    context.theme.backgroundTop(for: colorScheme),
                    context.theme.backgroundBottom(for: colorScheme),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .translationPresentation(isPresented: $isShowingFallbackTranslation, text: fallbackTranslationText)
        .sensoryFeedback(.impact(weight: .light), trigger: sendFeedbackTrigger)
        .onChange(of: dismissKeyboardTrigger) {
            dismissKeyboard()
        }
        .task {
            await assistant.prepareSession()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                assistant.releaseSession()
            }
        }
        .onDisappear {
            assistant.releaseSession()
        }
    }

    private func sendDraft() {
        let query = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !assistant.isGenerating else { return }
        draftText = ""
        isInputFocused = false
        sendFeedbackTrigger += 1

        if assistant.presentCachedSendIfAvailable(
            query,
            visibleTerms: context.visibleTerms,
            termLookups: context.termLookups
        ) {
            return
        }

        if assistant.availability.isReady {
            assistant.send(
                query,
                visibleTerms: context.visibleTerms,
                termLookups: context.termLookups
            )
        } else {
            fallbackTranslationText = query
            isShowingFallbackTranslation = true
        }
    }

    private func selectTerm(_ term: SynonymTerm) {
        guard !assistant.isGenerating else { return }
        isInputFocused = false
        sendFeedbackTrigger += 1
        onSpeakTerm(term)

        let lookup = context.lookup(for: term)
        if assistant.presentCachedTermIfAvailable(lookup) {
            return
        }

        if assistant.availability.isReady {
            assistant.askTerm(lookup)
        } else {
            fallbackTranslationText = term.word
            isShowingFallbackTranslation = true
        }
    }

    private func speakMessageTerm(_ term: SynonymTerm) {
        onSpeakTerm(term)
    }

    private func regenerateMessage(_ messageID: UUID) {
        guard !assistant.isGenerating else { return }
        isInputFocused = false
        sendFeedbackTrigger += 1
        assistant.regenerate(messageID: messageID)
    }

    private func stopGenerating() {
        assistant.stopGenerating()
    }

    private func dismissKeyboard() {
        guard isInputFocused else { return }
        isInputFocused = false
    }

    private func resetChat() {
        isInputFocused = false
        assistant.resetConversation()
    }

    private func retryAvailability() {
        Task {
            await assistant.prepareSession()
        }
    }

    private func closeDrawer() {
        isInputFocused = false
        onClose()
    }

    private func openTranslation(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        fallbackTranslationText = trimmed
        isShowingFallbackTranslation = true
    }
}

#Preview("Oyun İçi") {
    WordAssistantView(
        assistant: WordAssistantModel(previewMessages: []),
        context: AssistantContext(
            theme: LevelTheme.forLevel(1),
            levelTitle: "Bölüm 1",
            visibleTerms: [
                SynonymTerm(raw: "hire"),
                SynonymTerm(raw: "be apt to"),
                SynonymTerm(raw: "regarding"),
                SynonymTerm(raw: "potion"),
                SynonymTerm(raw: "withhold"),
                SynonymTerm(raw: "sanitation"),
                SynonymTerm(raw: "employ (a method)"),
                SynonymTerm(raw: "indispensable"),
                SynonymTerm(raw: "engender"),
                SynonymTerm(raw: "overwhelming"),
            ]
        ),
        onClose: {}
    )
    .preferredColorScheme(.light)
}

#Preview("Sohbetli Gece") {
    WordAssistantView(
        assistant: WordAssistantModel(
            previewMessages: [
                AssistantMessage(
                    role: .user,
                    text: "\"indispensable\" ne demek?",
                    lookupRawTerm: "indispensable"
                ),
                AssistantMessage(
                    role: .assistant,
                    text: "Good sleep is indispensable for long-term memory.\n*(İyi uyku uzun süreli hafıza için vazgeçilmezdir.)*\n\nClean drinking water remains indispensable for public health.\n*(Temiz içme suyu halk sağlığı için vazgeçilmez olmaya devam ediyor.)*",
                    isCached: true,
                    lookupRawTerm: "indispensable"
                ),
            ]
        ),
        context: AssistantContext(
            theme: LevelTheme.forLevel(1),
            levelTitle: "Bölüm 1",
            visibleTerms: [
                SynonymTerm(raw: "indispensable"),
                SynonymTerm(raw: "employ (a method)"),
                SynonymTerm(raw: "engender"),
            ]
        ),
        onClose: {}
    )
    .preferredColorScheme(.dark)
}
