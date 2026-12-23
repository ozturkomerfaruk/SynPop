import Foundation
import FoundationModels
import Observation

@Observable
@MainActor
final class WordAssistantModel {
    private struct RegenerationRestoreState {
        let messageID: UUID
        let text: String
        let isCached: Bool
        let isEnglishFallback: Bool
        let cacheKey: String?
    }

    private struct CachedExchangeContext {
        let term: String
        let answer: String
    }

    private static let maxTurnsPerSession = 4
    private static let cachePromptVersion = 1
    private static let defaultMaxResponseTokens = 160
    private static let warmMaxResponseTokens = 110
    private static let streamUpdateInterval: Duration = .milliseconds(80)

    private(set) var messages: [AssistantMessage] = []
    private(set) var isGenerating = false
    private(set) var availability: AssistantAvailability = .ready
    private(set) var usesEnglishFallbackMode = false

    private let model: SystemLanguageModel
    private let answerCache: AssistantAnswerCache
    private let isPreviewInstance: Bool
    private let thermalStateProvider: () -> ProcessInfo.ThermalState
    private var session: LanguageModelSession?
    private var sessionTurnCount = 0
    private var lastCachedExchange: CachedExchangeContext?
    private var activeTask: Task<Void, Never>?
    private var activeGenerationID: UUID?
    private var activeStreamingMessageID: UUID?
    private var activeRegenerationRestore: RegenerationRestoreState?
    private var hasCheckedAvailability = false
    private var prefersTurkishInstructions = true
    private var lastContextKey: AssistantContextKey?

    init(
        model: SystemLanguageModel = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        ),
        answerCache: AssistantAnswerCache? = nil,
        thermalStateProvider: @escaping () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
    ) {
        self.model = model
        self.answerCache = answerCache ?? AssistantAnswerCache()
        self.isPreviewInstance = false
        self.thermalStateProvider = thermalStateProvider
    }

    init(
        previewMessages: [AssistantMessage],
        previewAvailability: AssistantAvailability = .ready,
        usesEnglishFallbackMode: Bool = false,
        answerCache: AssistantAnswerCache? = nil,
        thermalStateProvider: @escaping () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
    ) {
        self.model = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        )
        self.answerCache = answerCache ?? AssistantAnswerCache(fileURL: nil)
        self.isPreviewInstance = true
        self.thermalStateProvider = thermalStateProvider
        self.messages = previewMessages
        self.availability = previewAvailability
        self.usesEnglishFallbackMode = usesEnglishFallbackMode
        self.hasCheckedAvailability = true
    }

    private var preferredLanguageCode: String {
        prefersTurkishInstructions ? "tr" : "en"
    }

    func refreshAvailability() {
        guard !isPreviewInstance else { return }
        let snapshot = Self.readAvailabilitySnapshot(for: model)
        hasCheckedAvailability = true
        applyAvailabilitySnapshot(snapshot)
    }

    func prepareSession() async {
        guard !isPreviewInstance else { return }
        async let preloadCache: Void = answerCache.preload()
        async let checkAvailability: Void = refreshAvailabilityAsync()
        _ = await (preloadCache, checkAvailability)
    }

    private func refreshAvailabilityAsync() async {
        guard !isPreviewInstance else { return }

        let targetModel = model
        let snapshot = await Task.detached(priority: .userInitiated) {
            Self.readAvailabilitySnapshot(for: targetModel)
        }.value

        hasCheckedAvailability = true
        applyAvailabilitySnapshot(snapshot)
    }

    private func applyAvailabilitySnapshot(_ snapshot: (availability: AssistantAvailability, supportsTurkish: Bool)) {
        availability = snapshot.availability
        if snapshot.availability.isReady {
            prefersTurkishInstructions = snapshot.supportsTurkish
            usesEnglishFallbackMode = !snapshot.supportsTurkish
        } else {
            session = nil
            sessionTurnCount = 0
        }
    }

    nonisolated private static func readAvailabilitySnapshot(
        for model: SystemLanguageModel
    ) -> (availability: AssistantAvailability, supportsTurkish: Bool) {
        switch model.availability {
        case .available:
            let supportsTurkish = model.supportsLocale(Locale(identifier: "tr"))
            return (.ready, supportsTurkish)
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return (.deviceNotEligible, false)
            case .appleIntelligenceNotEnabled:
                return (.appleIntelligenceNotEnabled, false)
            case .modelNotReady:
                return (.modelNotReady, false)
            @unknown default:
                return (.modelNotReady, false)
            }
        @unknown default:
            return (.modelNotReady, false)
        }
    }

    func presentCachedTermIfAvailable(_ term: SynonymTerm) -> Bool {
        guard !isGenerating else { return false }
        guard let cached = cachedLookup(for: term) else { return false }
        appendCachedAnswer(
            displayText: "\"\(term.raw)\" ne demek?",
            term: term,
            cacheKey: cached.key,
            entry: cached.entry
        )
        return true
    }

    func presentCachedSendIfAvailable(
        _ rawInput: String,
        visibleTerms: [SynonymTerm] = []
    ) -> Bool {
        guard !isGenerating else { return false }
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard let resolvedTerm = AssistantQueryNormalizer.resolveLookupTerm(
            from: trimmed,
            visibleTerms: visibleTerms
        ) else {
            return false
        }
        guard let cached = cachedLookup(for: resolvedTerm) else { return false }
        appendCachedAnswer(
            displayText: trimmed,
            term: resolvedTerm,
            cacheKey: cached.key,
            entry: cached.entry
        )
        return true
    }

    func askTerm(_ term: SynonymTerm) {
        guard !isGenerating else { return }

        let displayText = "\"\(term.raw)\" ne demek?"
        if let cached = cachedLookup(for: term) {
            appendCachedAnswer(
                displayText: displayText,
                term: term,
                cacheKey: cached.key,
                entry: cached.entry
            )
            return
        }

        submit(
            displayText: displayText,
            rawInput: term.raw,
            matchedTerm: term
        )
    }

    func send(_ rawInput: String, visibleTerms: [SynonymTerm] = []) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return }

        if let resolvedTerm = AssistantQueryNormalizer.resolveLookupTerm(
            from: trimmed,
            visibleTerms: visibleTerms
        ) {
            if let cached = cachedLookup(for: resolvedTerm) {
                appendCachedAnswer(
                    displayText: trimmed,
                    term: resolvedTerm,
                    cacheKey: cached.key,
                    entry: cached.entry
                )
                return
            }

            submit(
                displayText: trimmed,
                rawInput: resolvedTerm.raw,
                matchedTerm: resolvedTerm
            )
            return
        }

        submit(displayText: trimmed, rawInput: trimmed, matchedTerm: nil)
    }

    func regenerate(messageID: UUID) {
        guard !isGenerating else { return }
        guard let index = messages.indices.first(where: { messages[$0].id == messageID }) else { return }

        let existing = messages[index]
        guard existing.role == .assistant, let rawTerm = existing.lookupRawTerm else { return }
        let term = SynonymTerm(raw: rawTerm)

        if isPreviewInstance {
            messages[index].text = "**Anlamı:** Yeniden oluşturulmuş önizleme açıklamasıdır.\n\n**Örnek:** *Fresh context reinforces vocabulary memory.*\n*(Taze bağlam kelime hafızasını güçlendirir.)*"
            messages[index].isCached = false
            messages[index].isError = false
            return
        }

        let thermalState = thermalStateProvider()
        if thermalState == .critical {
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: "Telefon şu an çok sıcak olduğu için yeni açıklama üretilemedi. Mevcut kayıtlı yanıt korundu; istersen aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    isError: true,
                    fallbackQuery: term.word
                )
            )
            return
        }

        let restore = RegenerationRestoreState(
            messageID: messageID,
            text: existing.text,
            isCached: existing.isCached,
            isEnglishFallback: existing.isEnglishFallback,
            cacheKey: existing.cacheKey
        )

        session = nil
        sessionTurnCount = 0
        lastCachedExchange = nil

        let initialCacheKey = termCacheKey(for: term, languageCode: preferredLanguageCode)
        messages[index].text = ""
        messages[index].isStreaming = true
        messages[index].isError = false
        messages[index].isCached = false
        messages[index].isEnglishFallback = usesEnglishFallbackMode
        messages[index].cacheKey = initialCacheKey

        let generationID = UUID()
        let allowedRetries = thermalState == .serious ? 0 : 1
        activeGenerationID = generationID
        activeStreamingMessageID = messageID
        activeRegenerationRestore = restore
        isGenerating = true

        activeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeGenerationID == generationID {
                    self.isGenerating = false
                    self.activeTask = nil
                    self.activeGenerationID = nil
                    self.activeStreamingMessageID = nil
                    self.activeRegenerationRestore = nil
                }
            }

            if !self.hasCheckedAvailability {
                await self.refreshAvailabilityAsync()
            }

            guard !Task.isCancelled else {
                self.finalizeMessage(id: messageID, removeIfEmpty: true, restoreState: restore)
                return
            }

            guard self.availability.isReady else {
                self.failOrRestoreMessage(
                    id: messageID,
                    text: "Cihaz içi yapay zeka modeli şu an hazır değil. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    fallbackQuery: term.word
                )
                return
            }

            let effectiveCacheKey = self.termCacheKey(for: term, languageCode: self.preferredLanguageCode)
            self.updateMessage(id: messageID) { message in
                message.cacheKey = effectiveCacheKey
                message.isEnglishFallback = !self.prefersTurkishInstructions
            }

            await self.streamAnswer(
                rawInput: term.raw,
                matchedTerm: term,
                cacheKey: effectiveCacheKey,
                cachedFollowUpContext: nil,
                assistantMessageID: messageID,
                remainingRetries: allowedRetries
            )
        }
    }

    func stopGenerating() {
        activeTask?.cancel()
        activeTask = nil
        activeGenerationID = nil
        isGenerating = false

        let streamingID = activeStreamingMessageID
        let restore = activeRegenerationRestore
        activeStreamingMessageID = nil
        activeRegenerationRestore = nil

        if let streamingID {
            finalizeMessage(id: streamingID, removeIfEmpty: true, restoreState: restore)
        } else if let index = messages.indices.last, messages[index].isStreaming {
            finalizeMessage(id: messages[index].id, removeIfEmpty: true, restoreState: restore)
        }
    }

    func releaseSession() {
        stopGenerating()
        session = nil
        sessionTurnCount = 0
        answerCache.flush()
    }

    func syncContext(key: AssistantContextKey) {
        guard !isPreviewInstance else { return }
        guard lastContextKey != key else { return }
        lastContextKey = key
        clearActiveChatState()
    }

    func clearMessages(resettingContext: Bool = false) {
        clearActiveChatState()
        if resettingContext {
            lastContextKey = nil
        }
    }

    func resetConversation() {
        clearActiveChatState()
    }

    func clearAnswerCache() {
        answerCache.clear()
    }

    private func clearActiveChatState() {
        activeTask?.cancel()
        activeTask = nil
        activeGenerationID = nil
        activeStreamingMessageID = nil
        activeRegenerationRestore = nil
        if isGenerating {
            isGenerating = false
        }
        if !messages.isEmpty {
            messages.removeAll()
        }
        session = nil
        sessionTurnCount = 0
        lastCachedExchange = nil
    }

    private func appendCachedAnswer(
        displayText: String,
        term: SynonymTerm,
        cacheKey: String,
        entry: CachedAssistantAnswer
    ) {
        // Clear any prior live LLM session so a follow-up attaches to this cached word.
        session = nil
        sessionTurnCount = 0
        lastCachedExchange = CachedExchangeContext(term: term.raw, answer: entry.answer)

        messages.append(AssistantMessage(role: .user, text: displayText))
        messages.append(
            AssistantMessage(
                role: .assistant,
                text: entry.answer,
                fallbackQuery: term.word,
                isCached: true,
                isEnglishFallback: entry.languageCode == "en",
                lookupRawTerm: term.raw,
                cacheKey: cacheKey
            )
        )
    }

    private func submit(
        displayText: String,
        rawInput: String,
        matchedTerm: SynonymTerm?
    ) {
        guard !isGenerating else { return }

        if isPreviewInstance {
            messages.append(AssistantMessage(role: .user, text: displayText))
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: "**Anlamı:** Önizleme modunda örnek açıklamadır.\n\n**Örnek:** *Practice makes vocabulary stick.*\n*(Pratik yapmak kelimelerin kalıcı olmasını sağlar.)*",
                    fallbackQuery: matchedTerm?.word ?? rawInput,
                    lookupRawTerm: matchedTerm?.raw
                )
            )
            return
        }

        let fallbackWord = matchedTerm?.word ?? rawInput
        let thermalState = thermalStateProvider()

        if thermalState == .critical {
            messages.append(AssistantMessage(role: .user, text: displayText))
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: "Telefon şu an çok sıcak olduğu için cihaz içi yapay zeka geçici olarak duraklatıldı. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    isError: true,
                    fallbackQuery: fallbackWord
                )
            )
            return
        }

        // Start each vocabulary lookup with a clean session so older words
        // don't bloat the KV cache, while keeping the latest word available for a follow-up.
        if matchedTerm != nil || sessionTurnCount >= Self.maxTurnsPerSession {
            session = nil
            sessionTurnCount = 0
        }

        let pendingCachedContext: CachedExchangeContext?
        if matchedTerm == nil, session == nil {
            pendingCachedContext = lastCachedExchange
        } else {
            pendingCachedContext = nil
        }
        lastCachedExchange = nil

        let initialCacheKey = matchedTerm.map { termCacheKey(for: $0, languageCode: preferredLanguageCode) }
        let userMessage = AssistantMessage(role: .user, text: displayText)
        let placeholder = AssistantMessage(
            role: .assistant,
            text: "",
            isStreaming: true,
            fallbackQuery: fallbackWord,
            isEnglishFallback: usesEnglishFallbackMode,
            lookupRawTerm: matchedTerm?.raw,
            cacheKey: initialCacheKey
        )
        messages.append(userMessage)
        messages.append(placeholder)

        let assistantMessageID = placeholder.id
        let generationID = UUID()
        let allowedRetries = thermalState == .serious ? 0 : 1
        activeGenerationID = generationID
        activeStreamingMessageID = assistantMessageID
        activeRegenerationRestore = nil
        isGenerating = true

        activeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeGenerationID == generationID {
                    self.isGenerating = false
                    self.activeTask = nil
                    self.activeGenerationID = nil
                    self.activeStreamingMessageID = nil
                    self.activeRegenerationRestore = nil
                }
            }

            if !self.hasCheckedAvailability {
                await self.refreshAvailabilityAsync()
            }

            guard !Task.isCancelled else {
                self.finalizeMessage(id: assistantMessageID, removeIfEmpty: true)
                return
            }

            // Availability refresh may have switched locale (e.g., Turkish -> English fallback);
            // re-check the cache for the resolved language before running on-device inference.
            if let matchedTerm, let cached = self.cachedLookup(for: matchedTerm) {
                self.lastCachedExchange = CachedExchangeContext(
                    term: matchedTerm.raw,
                    answer: cached.entry.answer
                )
                self.updateMessage(id: assistantMessageID) { message in
                    message.text = cached.entry.answer
                    message.isStreaming = false
                    message.isError = false
                    message.isCached = true
                    message.isEnglishFallback = cached.entry.languageCode == "en"
                    message.cacheKey = cached.key
                }
                return
            }

            guard self.availability.isReady else {
                self.failMessage(
                    id: assistantMessageID,
                    text: "Cihaz içi yapay zeka modeli şu an hazır değil. Aşağıdan çevrimdışı çeviriye bakabilirsin."
                )
                return
            }

            let effectiveCacheKey = matchedTerm.map {
                self.termCacheKey(for: $0, languageCode: self.preferredLanguageCode)
            }
            self.updateMessage(id: assistantMessageID) { message in
                message.cacheKey = effectiveCacheKey
                message.isEnglishFallback = !self.prefersTurkishInstructions
            }

            await self.streamAnswer(
                rawInput: rawInput,
                matchedTerm: matchedTerm,
                cacheKey: effectiveCacheKey,
                cachedFollowUpContext: pendingCachedContext,
                assistantMessageID: assistantMessageID,
                remainingRetries: allowedRetries
            )
        }
    }

    private func streamAnswer(
        rawInput: String,
        matchedTerm: SynonymTerm?,
        cacheKey: String?,
        cachedFollowUpContext: CachedExchangeContext?,
        assistantMessageID: UUID,
        remainingRetries: Int,
        overridePrompt: String? = nil,
        overrideSession: LanguageModelSession? = nil
    ) async {
        let activeSession = overrideSession ?? ensureSession()
        let promptText = overridePrompt ?? buildPrompt(
            rawInput: rawInput,
            matchedTerm: matchedTerm,
            cachedFollowUpContext: cachedFollowUpContext
        )
        let maxTokens = thermalStateProvider() == .serious
            ? Self.warmMaxResponseTokens
            : Self.defaultMaxResponseTokens
        let options = GenerationOptions(temperature: 0.4, maximumResponseTokens: maxTokens)

        do {
            let clock = ContinuousClock()
            var lastUIUpdate = clock.now - Self.streamUpdateInterval
            var latestContent = ""

            let stream = activeSession.streamResponse(to: Prompt(promptText), options: options)
            for try await snapshot in stream {
                if Task.isCancelled { break }
                latestContent = snapshot.content
                let now = clock.now
                if now - lastUIUpdate >= Self.streamUpdateInterval {
                    lastUIUpdate = now
                    updateMessage(id: assistantMessageID) { message in
                        message.text = latestContent
                    }
                }
            }

            if !Task.isCancelled && !latestContent.isEmpty {
                let resolvedLanguage = preferredLanguageCode
                updateMessage(id: assistantMessageID) { message in
                    message.text = latestContent
                    message.isCached = false
                    message.isEnglishFallback = resolvedLanguage == "en"
                    message.cacheKey = cacheKey
                }
                if let cacheKey {
                    answerCache.store(
                        answer: latestContent,
                        languageCode: resolvedLanguage,
                        promptVersion: Self.cachePromptVersion,
                        for: cacheKey
                    )
                }
                if overrideSession == nil {
                    sessionTurnCount += 1
                }
                activeRegenerationRestore = nil
            }

            finalizeMessage(
                id: assistantMessageID,
                removeIfEmpty: Task.isCancelled,
                restoreState: Task.isCancelled ? activeRegenerationRestore : nil
            )
        } catch is CancellationError {
            finalizeMessage(
                id: assistantMessageID,
                removeIfEmpty: true,
                restoreState: activeRegenerationRestore
            )
        } catch let error as LanguageModelError {
            switch error {
            case .contextSizeExceeded:
                if remainingRetries > 0 {
                    session = nil
                    sessionTurnCount = 0
                    clearMessageText(id: assistantMessageID)
                    await streamAnswer(
                        rawInput: rawInput,
                        matchedTerm: matchedTerm,
                        cacheKey: cacheKey,
                        cachedFollowUpContext: cachedFollowUpContext,
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1
                    )
                    return
                }
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Sohbet geçmişi doldu. Üstten sohbeti temizleyip tekrar sorabilirsin.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )

            case .unsupportedLanguageOrLocale:
                if remainingRetries > 0 && prefersTurkishInstructions {
                    prefersTurkishInstructions = false
                    usesEnglishFallbackMode = true
                    session = nil
                    sessionTurnCount = 0
                    clearMessageText(id: assistantMessageID)
                    let fallbackCacheKey = matchedTerm.map { termCacheKey(for: $0, languageCode: "en") }
                    updateMessage(id: assistantMessageID) { message in
                        message.cacheKey = fallbackCacheKey
                        message.isEnglishFallback = true
                    }
                    await streamAnswer(
                        rawInput: rawInput,
                        matchedTerm: matchedTerm,
                        cacheKey: fallbackCacheKey,
                        cachedFollowUpContext: cachedFollowUpContext,
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1
                    )
                    return
                }
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Cihazdaki yerel model bu dili desteklemiyor. Aşağıdan çevrimdışı çeviriyle bakabilirsin.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )

            case .guardrailViolation, .refusal:
                if remainingRetries > 0 {
                    let wordToDefine = matchedTerm?.word ?? rawInput
                    let cleanSession = LanguageModelSession(
                        model: model,
                        instructions: Instructions(
                            prefersTurkishInstructions
                                ? Self.minimalTurkishInstructions
                                : Self.minimalEnglishInstructions
                        )
                    )
                    let neutralPrompt = prefersTurkishInstructions
                        ? "İngilizce sözlük maddesi olarak \"\(wordToDefine)\" ifadesinin Türkçe karşılığını ve kısa bir örnek cümlesini yaz."
                        : "Define the English dictionary term \"\(wordToDefine)\" briefly with one short example sentence."
                    clearMessageText(id: assistantMessageID)
                    await streamAnswer(
                        rawInput: rawInput,
                        matchedTerm: matchedTerm,
                        cacheKey: cacheKey,
                        cachedFollowUpContext: nil,
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1,
                        overridePrompt: neutralPrompt,
                        overrideSession: cleanSession
                    )
                    return
                }
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel model bu kelimeye filtre nedeniyle yanıt vermedi. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )

            case .rateLimited:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel model şu an yoğun. Birkaç saniye bekleyip tekrar dene.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )

            case .timeout:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yanıt süresi doldu. Lütfen tekrar dene.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )

            default:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel modelden yanıt alınamadı. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )
            }
        } catch let error as LanguageModelSession.Error {
            switch error {
            case .concurrentRequests, .transcriptMutationWhileResponding:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Önceki yanıt henüz tamamlanmadı. Kısa bir an bekleyip tekrar dene.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )
            @unknown default:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Oturum hatası oluştu. Lütfen tekrar dene.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )
            }
        } catch let error as SystemLanguageModel.Error {
            switch error {
            case .assetsUnavailable:
                await refreshAvailabilityAsync()
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Cihaz içi yapay zeka modeli şu an hazır değil.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )
            @unknown default:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel model şu an kullanılamıyor.",
                    fallbackQuery: matchedTerm?.word ?? rawInput
                )
            }
        } catch {
            failOrRestoreMessage(
                id: assistantMessageID,
                text: "Yanıt oluşturulurken bir sorun oluştu. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                fallbackQuery: matchedTerm?.word ?? rawInput
            )
        }
    }

    private func cachedLookup(for term: SynonymTerm) -> (key: String, entry: CachedAssistantAnswer)? {
        let primaryLanguage = preferredLanguageCode
        let primaryKey = termCacheKey(for: term, languageCode: primaryLanguage)
        if let entry = answerCache.entry(for: primaryKey, promptVersion: Self.cachePromptVersion) {
            return (primaryKey, entry)
        }

        if !availability.isReady {
            let alternateLanguage = primaryLanguage == "tr" ? "en" : "tr"
            let alternateKey = termCacheKey(for: term, languageCode: alternateLanguage)
            if let entry = answerCache.entry(for: alternateKey, promptVersion: Self.cachePromptVersion) {
                return (alternateKey, entry)
            }
        }

        return nil
    }

    private func termCacheKey(for term: SynonymTerm, languageCode: String) -> String {
        AssistantQueryNormalizer.cacheKey(for: term, languageCode: languageCode)
    }

    private func ensureSession() -> LanguageModelSession {
        if let session {
            return session
        }

        let instructions = prefersTurkishInstructions
            ? Self.turkishInstructions
            : Self.englishFallbackInstructions
        let newSession = LanguageModelSession(
            model: model,
            instructions: Instructions(instructions)
        )
        session = newSession
        sessionTurnCount = 0
        return newSession
    }

    private func buildPrompt(
        rawInput: String,
        matchedTerm: SynonymTerm?,
        cachedFollowUpContext: CachedExchangeContext?
    ) -> String {
        if let term = matchedTerm {
            if prefersTurkishInstructions {
                if let hint = term.hint {
                    return "İngilizce \"\(term.word)\" ifadesinin \"(\(hint))\" bağlamındaki Türkçe anlamını ve örnek cümlesini yaz."
                }
                return "İngilizce \"\(term.word)\" ifadesinin Türkçe anlamını ve örnek cümlesini yaz."
            }

            if let hint = term.hint {
                return "Explain the English dictionary term \"\(term.word)\" in the context of \"(\(hint))\" with one short example sentence."
            }
            return "Explain the English dictionary term \"\(term.word)\" briefly with one short example sentence."
        }

        if let prior = cachedFollowUpContext {
            if prefersTurkishInstructions {
                return """
                    Kullanıcı az önce "\(prior.term)" ifadesini sordu ve şu açıklama verildi:
                    \(prior.answer)

                    Kullanıcının takip sorusu: \(rawInput)
                    İngilizce eş anlamlı kelime vermeden kısa ve net Türkçe cevap ver.
                    """
            }

            return """
                The user just asked about "\(prior.term)" and received this explanation:
                \(prior.answer)

                Follow-up question: \(rawInput)
                Answer briefly without listing English synonyms.
                """
        }

        if prefersTurkishInstructions {
            return rawInput
        }
        return "Explain this English vocabulary question briefly without listing synonyms: \(rawInput)"
    }

    private func updateMessage(id: UUID, mutate: (inout AssistantMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        mutate(&messages[index])
    }

    private func clearMessageText(id: UUID) {
        updateMessage(id: id) { message in
            message.text = ""
        }
    }

    private func finalizeMessage(
        id: UUID,
        removeIfEmpty: Bool = false,
        restoreState: RegenerationRestoreState? = nil
    ) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].isStreaming = false

        let isEmpty = messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty {
            if let restoreState, restoreState.messageID == id {
                messages[index].text = restoreState.text
                messages[index].isCached = restoreState.isCached
                messages[index].isEnglishFallback = restoreState.isEnglishFallback
                messages[index].cacheKey = restoreState.cacheKey
                messages[index].isError = false
            } else if removeIfEmpty {
                messages.remove(at: index)
            }
        }
    }

    private func failOrRestoreMessage(id: UUID, text: String, fallbackQuery: String) {
        if let restore = activeRegenerationRestore, restore.messageID == id {
            activeRegenerationRestore = nil
            updateMessage(id: id) { message in
                message.text = restore.text
                message.isStreaming = false
                message.isError = false
                message.isCached = restore.isCached
                message.isEnglishFallback = restore.isEnglishFallback
                message.cacheKey = restore.cacheKey
            }
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: text,
                    isError: true,
                    fallbackQuery: fallbackQuery
                )
            )
            return
        }

        failMessage(id: id, text: text)
    }

    private func failMessage(id: UUID, text: String) {
        updateMessage(id: id) { message in
            message.text = text
            message.isStreaming = false
            message.isError = true
        }
    }

    private static let turkishInstructions = """
        Sen bir İngilizce-Türkçe kelime sözlüğü asistanısın.
        Kullanıcı bir İngilizce kelime veya ifade sorduğunda şu formatta kısa ve net Türkçe cevap ver:
        **Anlamı:** Kelimenin Türkçe anlamı, kelime türü ve varsa kısa kullanım bağlamı.
        **Örnek:** Sorulan ifadeyi içeren 1 kısa İngilizce cümle ve altında Türkçe çevirisi.
        Parantez içinde bağlam verildiyse (örneğin "employ (staff)"), sadece o anlamı açıkla.
        Oyun spoyleri olmaması için cevapta İngilizce eş anlamlı kelimelere yer verme; sadece sorulan ifadenin kendisini kullan.
        """

    private static let minimalTurkishInstructions = """
        Sen bir İngilizce-Türkçe sözlük asistanısın.
        Sorulan İngilizce ifadenin Türkçe anlamını ve kısa bir örnek cümlesini ver. Cevapta başka İngilizce eş anlamlı kelime kullanma.
        """

    private static let englishFallbackInstructions = """
        You are an English dictionary tutor.
        When asked about an English word or phrase, give a brief meaning, part of speech, and one short example sentence using that exact phrase.
        Avoid listing English synonyms so the user can guess them in the game.
        """

    private static let minimalEnglishInstructions = """
        You are an English dictionary assistant. Briefly explain the requested word with one short example sentence, without listing synonyms.
        """
}
