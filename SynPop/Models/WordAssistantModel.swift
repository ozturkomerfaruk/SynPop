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
        let lookup: AssistantTermLookup
        let answer: String
    }

    private struct SpoilerLeakError: Error {
        let cleanPartialContent: String?
    }

    private struct StreamResult {
        let content: String
        let shouldCache: Bool
    }

    private static let maxTurnsPerSession = 4
    private static let cachePromptVersion = 3
    private static let defaultMaxResponseTokens = 200
    private static let warmMaxResponseTokens = 150
    private static let generationTemperature = 0.2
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
    private var lastActiveLookup: AssistantTermLookup?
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

    func presentCachedTermIfAvailable(_ lookup: AssistantTermLookup) -> Bool {
        guard !isGenerating else { return false }
        guard let cached = cachedLookup(for: lookup) else { return false }
        appendCachedAnswer(
            displayText: "\"\(lookup.term.raw)\" ne demek?",
            lookup: lookup,
            cacheKey: cached.key,
            entry: cached.entry
        )
        return true
    }

    func presentCachedSendIfAvailable(
        _ rawInput: String,
        visibleTerms: [SynonymTerm] = [],
        termLookups: [String: AssistantTermLookup] = [:]
    ) -> Bool {
        guard !isGenerating else { return false }
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard let resolvedLookup = resolveLookup(
            from: trimmed,
            visibleTerms: visibleTerms,
            termLookups: termLookups
        ) else {
            return false
        }
        guard let cached = cachedLookup(for: resolvedLookup) else { return false }
        appendCachedAnswer(
            displayText: trimmed,
            lookup: resolvedLookup,
            cacheKey: cached.key,
            entry: cached.entry
        )
        return true
    }

    func askTerm(_ lookup: AssistantTermLookup) {
        guard !isGenerating else { return }

        let displayText = "\"\(lookup.term.raw)\" ne demek?"
        if let cached = cachedLookup(for: lookup) {
            appendCachedAnswer(
                displayText: displayText,
                lookup: lookup,
                cacheKey: cached.key,
                entry: cached.entry
            )
            return
        }

        submit(
            displayText: displayText,
            rawInput: lookup.term.raw,
            matchedLookup: lookup
        )
    }

    func send(
        _ rawInput: String,
        visibleTerms: [SynonymTerm] = [],
        termLookups: [String: AssistantTermLookup] = [:]
    ) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return }

        if let resolvedLookup = resolveLookup(
            from: trimmed,
            visibleTerms: visibleTerms,
            termLookups: termLookups
        ) {
            if let cached = cachedLookup(for: resolvedLookup) {
                appendCachedAnswer(
                    displayText: trimmed,
                    lookup: resolvedLookup,
                    cacheKey: cached.key,
                    entry: cached.entry
                )
                return
            }

            submit(
                displayText: trimmed,
                rawInput: resolvedLookup.term.raw,
                matchedLookup: resolvedLookup
            )
            return
        }

        submit(displayText: trimmed, rawInput: trimmed, matchedLookup: nil)
    }

    func regenerate(messageID: UUID) {
        guard !isGenerating else { return }
        guard let index = messages.indices.first(where: { messages[$0].id == messageID }) else { return }

        let existing = messages[index]
        guard existing.role == .assistant, let lookup = existing.lookup else { return }

        if isPreviewInstance {
            messages[index].text = "Fresh context reinforces vocabulary memory.\n*(Taze bağlam kelime hafızasını güçlendirir.)*\n\nRegular practice builds confidence in academic reading.\n*(Düzenli pratik akademik okumada güven oluşturur.)*"
            messages[index].isCached = false
            messages[index].isError = false
            return
        }

        let thermalState = thermalStateProvider()
        if thermalState == .critical {
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: "Telefon şu an çok sıcak olduğu için yeni örnekler üretilemedi. Mevcut kayıtlı yanıt korundu; istersen aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    isError: true,
                    fallbackQuery: lookup.term.word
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
        lastActiveLookup = lookup

        let initialCacheKey = termCacheKey(for: lookup, languageCode: preferredLanguageCode)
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
                    fallbackQuery: lookup.term.word
                )
                return
            }

            let effectiveCacheKey = self.termCacheKey(for: lookup, languageCode: self.preferredLanguageCode)
            self.updateMessage(id: messageID) { message in
                message.cacheKey = effectiveCacheKey
                message.isEnglishFallback = !self.prefersTurkishInstructions
            }

            await self.streamAnswer(
                rawInput: lookup.term.raw,
                matchedLookup: lookup,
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

    private func resolveLookup(
        from rawInput: String,
        visibleTerms: [SynonymTerm],
        termLookups: [String: AssistantTermLookup]
    ) -> AssistantTermLookup? {
        guard let resolvedTerm = AssistantQueryNormalizer.resolveLookupTerm(
            from: rawInput,
            visibleTerms: visibleTerms
        ) else {
            return nil
        }
        return termLookups[resolvedTerm.normalizedFull] ?? AssistantTermLookup(term: resolvedTerm)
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
        lastActiveLookup = nil
    }

    private func appendCachedAnswer(
        displayText: String,
        lookup: AssistantTermLookup,
        cacheKey: String,
        entry: CachedAssistantAnswer
    ) {
        // Clear any prior live LLM session so a follow-up attaches to this cached word.
        session = nil
        sessionTurnCount = 0
        lastCachedExchange = CachedExchangeContext(lookup: lookup, answer: entry.answer)
        lastActiveLookup = lookup

        messages.append(AssistantMessage(role: .user, text: displayText, lookup: lookup))
        messages.append(
            AssistantMessage(
                role: .assistant,
                text: entry.answer,
                fallbackQuery: lookup.term.word,
                isCached: true,
                isEnglishFallback: entry.languageCode == "en",
                lookup: lookup,
                cacheKey: cacheKey
            )
        )
    }

    private func submit(
        displayText: String,
        rawInput: String,
        matchedLookup: AssistantTermLookup?
    ) {
        guard !isGenerating else { return }

        if isPreviewInstance {
            messages.append(AssistantMessage(role: .user, text: displayText, lookup: matchedLookup))
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: "The runner maintained a steady speed throughout the marathon.\n*(Koşucu maraton boyunca sabit bir hız korudu.)*\n\nWe need to increase the speed of data processing.\n*(Veri işlemenin hızını artırmamız gerekiyor.)*",
                    fallbackQuery: matchedLookup?.term.word ?? rawInput,
                    lookup: matchedLookup
                )
            )
            return
        }

        let fallbackWord = matchedLookup?.term.word ?? rawInput
        let thermalState = thermalStateProvider()

        if thermalState == .critical {
            messages.append(AssistantMessage(role: .user, text: displayText, lookup: matchedLookup))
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
        if matchedLookup != nil || sessionTurnCount >= Self.maxTurnsPerSession {
            session = nil
            sessionTurnCount = 0
        }

        if let matchedLookup {
            lastActiveLookup = matchedLookup
        }

        let pendingCachedContext: CachedExchangeContext?
        if matchedLookup == nil, session == nil {
            pendingCachedContext = lastCachedExchange
        } else {
            pendingCachedContext = nil
        }
        lastCachedExchange = nil

        let initialCacheKey = matchedLookup.map { termCacheKey(for: $0, languageCode: preferredLanguageCode) }
        let userMessage = AssistantMessage(role: .user, text: displayText, lookup: matchedLookup)
        let placeholder = AssistantMessage(
            role: .assistant,
            text: "",
            isStreaming: true,
            fallbackQuery: fallbackWord,
            isEnglishFallback: usesEnglishFallbackMode,
            lookup: matchedLookup,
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
            if let matchedLookup, let cached = self.cachedLookup(for: matchedLookup) {
                self.lastCachedExchange = CachedExchangeContext(
                    lookup: matchedLookup,
                    answer: cached.entry.answer
                )
                self.lastActiveLookup = matchedLookup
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

            let effectiveCacheKey = matchedLookup.map {
                self.termCacheKey(for: $0, languageCode: self.preferredLanguageCode)
            }
            self.updateMessage(id: assistantMessageID) { message in
                message.cacheKey = effectiveCacheKey
                message.isEnglishFallback = !self.prefersTurkishInstructions
            }

            await self.streamAnswer(
                rawInput: rawInput,
                matchedLookup: matchedLookup,
                cacheKey: effectiveCacheKey,
                cachedFollowUpContext: pendingCachedContext,
                assistantMessageID: assistantMessageID,
                remainingRetries: allowedRetries
            )
        }
    }

    private func streamAnswer(
        rawInput: String,
        matchedLookup: AssistantTermLookup?,
        cacheKey: String?,
        cachedFollowUpContext: CachedExchangeContext?,
        assistantMessageID: UUID,
        remainingRetries: Int,
        overridePrompt: String? = nil,
        overrideSession: LanguageModelSession? = nil,
        useStructuredOutput: Bool? = nil,
        includeSiblingReference: Bool = true
    ) async {
        let activeSession = overrideSession ?? ensureSession()
        let shouldUseStructuredOutput = useStructuredOutput ?? (matchedLookup != nil)
        let promptText = overridePrompt ?? buildPrompt(
            rawInput: rawInput,
            matchedLookup: matchedLookup,
            cachedFollowUpContext: cachedFollowUpContext,
            useStructuredOutput: shouldUseStructuredOutput,
            includeSiblingReference: includeSiblingReference
        )
        let maxTokens = thermalStateProvider() == .serious
            ? Self.warmMaxResponseTokens
            : Self.defaultMaxResponseTokens
        let options = GenerationOptions(
            temperature: Self.generationTemperature,
            maximumResponseTokens: maxTokens
        )
        let activeGuardLookup = matchedLookup ?? cachedFollowUpContext?.lookup ?? lastActiveLookup
        let spoilerGuard = activeGuardLookup.map { AssistantSpoilerGuard(lookup: $0) }
        let fallbackWord = matchedLookup?.term.word ?? rawInput

        do {
            let result: StreamResult
            if shouldUseStructuredOutput {
                if prefersTurkishInstructions {
                    result = try await streamStructuredTurkishExamples(
                        session: activeSession,
                        promptText: promptText,
                        options: options,
                        spoilerGuard: spoilerGuard,
                        assistantMessageID: assistantMessageID
                    )
                } else {
                    result = try await streamStructuredEnglishExamples(
                        session: activeSession,
                        promptText: promptText,
                        options: options,
                        spoilerGuard: spoilerGuard,
                        assistantMessageID: assistantMessageID
                    )
                }
            } else {
                result = try await streamPlainTextAnswer(
                    session: activeSession,
                    promptText: promptText,
                    options: options,
                    spoilerGuard: spoilerGuard,
                    assistantMessageID: assistantMessageID
                )
            }

            if !Task.isCancelled && !result.content.isEmpty {
                let resolvedLanguage = preferredLanguageCode
                updateMessage(id: assistantMessageID) { message in
                    message.text = result.content
                    message.isCached = false
                    message.isEnglishFallback = resolvedLanguage == "en"
                    message.cacheKey = cacheKey
                }
                if let cacheKey, result.shouldCache {
                    answerCache.store(
                        answer: result.content,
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
        } catch let leak as SpoilerLeakError {
            if remainingRetries > 0 {
                session = nil
                sessionTurnCount = 0
                clearMessageText(id: assistantMessageID)
                await streamAnswer(
                    rawInput: rawInput,
                    matchedLookup: matchedLookup,
                    cacheKey: cacheKey,
                    cachedFollowUpContext: cachedFollowUpContext,
                    assistantMessageID: assistantMessageID,
                    remainingRetries: remainingRetries - 1,
                    overridePrompt: nil,
                    overrideSession: nil,
                    useStructuredOutput: shouldUseStructuredOutput,
                    includeSiblingReference: false
                )
                return
            }

            if let safePartial = leak.cleanPartialContent, !safePartial.isEmpty {
                let resolvedLanguage = preferredLanguageCode
                updateMessage(id: assistantMessageID) { message in
                    message.text = safePartial
                    message.isCached = false
                    message.isEnglishFallback = resolvedLanguage == "en"
                    message.cacheKey = cacheKey
                }
                activeRegenerationRestore = nil
                finalizeMessage(id: assistantMessageID)
                return
            }

            failOrRestoreMessage(
                id: assistantMessageID,
                text: "Spoyler koruması nedeniyle yanıt gizlendi. Tekrar deneyebilir veya aşağıdan çevrimdışı çeviriye bakabilirsin.",
                fallbackQuery: fallbackWord
            )
        } catch is GeneratedContent.ParsingError {
            if shouldUseStructuredOutput && remainingRetries > 0 {
                clearMessageText(id: assistantMessageID)
                await streamAnswer(
                    rawInput: rawInput,
                    matchedLookup: matchedLookup,
                    cacheKey: cacheKey,
                    cachedFollowUpContext: cachedFollowUpContext,
                    assistantMessageID: assistantMessageID,
                    remainingRetries: remainingRetries - 1,
                    overridePrompt: overridePrompt,
                    overrideSession: overrideSession,
                    useStructuredOutput: false,
                    includeSiblingReference: includeSiblingReference
                )
                return
            }
            failOrRestoreMessage(
                id: assistantMessageID,
                text: "Yanıt biçimlendirilemedi. Lütfen tekrar dene.",
                fallbackQuery: fallbackWord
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
                        matchedLookup: matchedLookup,
                        cacheKey: cacheKey,
                        cachedFollowUpContext: cachedFollowUpContext,
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1,
                        useStructuredOutput: shouldUseStructuredOutput,
                        includeSiblingReference: includeSiblingReference
                    )
                    return
                }
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Sohbet geçmişi doldu. Üstten sohbeti temizleyip tekrar sorabilirsin.",
                    fallbackQuery: fallbackWord
                )

            case .unsupportedGenerationGuide, .unsupportedCapability:
                if shouldUseStructuredOutput && remainingRetries > 0 {
                    clearMessageText(id: assistantMessageID)
                    await streamAnswer(
                        rawInput: rawInput,
                        matchedLookup: matchedLookup,
                        cacheKey: cacheKey,
                        cachedFollowUpContext: cachedFollowUpContext,
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1,
                        overridePrompt: overridePrompt,
                        overrideSession: overrideSession,
                        useStructuredOutput: false,
                        includeSiblingReference: includeSiblingReference
                    )
                    return
                }
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel modelden yanıt alınamadı. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    fallbackQuery: fallbackWord
                )

            case .unsupportedLanguageOrLocale:
                if remainingRetries > 0 && prefersTurkishInstructions {
                    prefersTurkishInstructions = false
                    usesEnglishFallbackMode = true
                    session = nil
                    sessionTurnCount = 0
                    clearMessageText(id: assistantMessageID)
                    let fallbackCacheKey = matchedLookup.map { termCacheKey(for: $0, languageCode: "en") }
                    updateMessage(id: assistantMessageID) { message in
                        message.cacheKey = fallbackCacheKey
                        message.isEnglishFallback = true
                    }
                    await streamAnswer(
                        rawInput: rawInput,
                        matchedLookup: matchedLookup,
                        cacheKey: fallbackCacheKey,
                        cachedFollowUpContext: cachedFollowUpContext,
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1,
                        useStructuredOutput: shouldUseStructuredOutput,
                        includeSiblingReference: includeSiblingReference
                    )
                    return
                }
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Cihazdaki yerel model bu dili desteklemiyor. Aşağıdan çevrimdışı çeviriyle bakabilirsin.",
                    fallbackQuery: fallbackWord
                )

            case .guardrailViolation, .refusal:
                if remainingRetries > 0 {
                    let wordToDefine = matchedLookup?.term.word ?? rawInput
                    let contextNote: String
                    if let hint = matchedLookup?.term.hint {
                        contextNote = prefersTurkishInstructions
                            ? " yalnızca \"\(hint)\" bağlamında"
                            : " only in the context of \"\(hint)\""
                    } else {
                        contextNote = ""
                    }
                    let cleanSession = LanguageModelSession(
                        model: model,
                        instructions: Instructions(
                            prefersTurkishInstructions
                                ? Self.minimalTurkishInstructions
                                : Self.minimalEnglishInstructions
                        )
                    )
                    let neutralPrompt = prefersTurkishInstructions
                        ? "İngilizce \"\(wordToDefine)\" ifadesini\(contextNote) içeren 2 farklı kısa İngilizce örnek cümle ve her birinin Türkçe çevirisini yaz. Kelime anlamı veya İngilizce eş anlamlı yazma."
                        : "Write 2 different short English example sentences using \"\(wordToDefine)\"\(contextNote). Do not write a definition or list synonyms."
                    clearMessageText(id: assistantMessageID)
                    await streamAnswer(
                        rawInput: rawInput,
                        matchedLookup: matchedLookup,
                        cacheKey: cacheKey,
                        cachedFollowUpContext: nil,
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1,
                        overridePrompt: neutralPrompt,
                        overrideSession: cleanSession,
                        useStructuredOutput: matchedLookup != nil,
                        includeSiblingReference: false
                    )
                    return
                }
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel model bu kelimeye filtre nedeniyle yanıt vermedi. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    fallbackQuery: fallbackWord
                )

            case .rateLimited:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel model şu an yoğun. Birkaç saniye bekleyip tekrar dene.",
                    fallbackQuery: fallbackWord
                )

            case .timeout:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yanıt süresi doldu. Lütfen tekrar dene.",
                    fallbackQuery: fallbackWord
                )

            default:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel modelden yanıt alınamadı. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                    fallbackQuery: fallbackWord
                )
            }
        } catch let error as LanguageModelSession.Error {
            switch error {
            case .concurrentRequests, .transcriptMutationWhileResponding:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Önceki yanıt henüz tamamlanmadı. Kısa bir an bekleyip tekrar dene.",
                    fallbackQuery: fallbackWord
                )
            @unknown default:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Oturum hatası oluştu. Lütfen tekrar dene.",
                    fallbackQuery: fallbackWord
                )
            }
        } catch let error as SystemLanguageModel.Error {
            switch error {
            case .assetsUnavailable:
                await refreshAvailabilityAsync()
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Cihaz içi yapay zeka modeli şu an hazır değil.",
                    fallbackQuery: fallbackWord
                )
            @unknown default:
                failOrRestoreMessage(
                    id: assistantMessageID,
                    text: "Yerel model şu an kullanılamıyor.",
                    fallbackQuery: fallbackWord
                )
            }
        } catch {
            failOrRestoreMessage(
                id: assistantMessageID,
                text: "Yanıt oluşturulurken bir sorun oluştu. Aşağıdan çevrimdışı çeviriye bakabilirsin.",
                fallbackQuery: fallbackWord
            )
        }
    }

    private func streamStructuredTurkishExamples(
        session: LanguageModelSession,
        promptText: String,
        options: GenerationOptions,
        spoilerGuard: AssistantSpoilerGuard?,
        assistantMessageID: UUID
    ) async throws -> StreamResult {
        let clock = ContinuousClock()
        var lastUIUpdate = clock.now - Self.streamUpdateInterval
        var latestContent = ""
        var latestFirstPair = ""
        var latestPairCount = 0

        let stream = session.streamResponse(
            to: Prompt(promptText),
            generating: TurkishTermExamples.self,
            options: options
        )
        for try await snapshot in stream {
            if Task.isCancelled { break }
            let formatted = Self.formatTurkishExamples(
                firstExample: snapshot.content.firstEnglishExample,
                firstTranslation: snapshot.content.firstTurkishTranslation,
                secondExample: snapshot.content.secondEnglishExample,
                secondTranslation: snapshot.content.secondTurkishTranslation
            )
            guard !formatted.text.isEmpty else { continue }

            if let spoilerGuard, spoilerGuard.containsSpoiler(in: formatted.text) {
                let candidateFirst = !formatted.firstPair.isEmpty ? formatted.firstPair : latestFirstPair
                let salvage = !candidateFirst.isEmpty && !spoilerGuard.containsSpoiler(in: candidateFirst)
                    ? candidateFirst
                    : nil
                throw SpoilerLeakError(cleanPartialContent: salvage)
            }

            latestContent = formatted.text
            latestPairCount = formatted.pairCount
            if !formatted.firstPair.isEmpty {
                latestFirstPair = formatted.firstPair
            }

            let now = clock.now
            if now - lastUIUpdate >= Self.streamUpdateInterval {
                lastUIUpdate = now
                updateMessage(id: assistantMessageID) { message in
                    message.text = latestContent
                }
            }
        }
        return StreamResult(content: latestContent, shouldCache: latestPairCount >= 2)
    }

    private func streamStructuredEnglishExamples(
        session: LanguageModelSession,
        promptText: String,
        options: GenerationOptions,
        spoilerGuard: AssistantSpoilerGuard?,
        assistantMessageID: UUID
    ) async throws -> StreamResult {
        let clock = ContinuousClock()
        var lastUIUpdate = clock.now - Self.streamUpdateInterval
        var latestContent = ""
        var latestFirstSentence = ""
        var latestSentenceCount = 0

        let stream = session.streamResponse(
            to: Prompt(promptText),
            generating: EnglishTermExamples.self,
            options: options
        )
        for try await snapshot in stream {
            if Task.isCancelled { break }
            let formatted = Self.formatEnglishExamples(
                firstExample: snapshot.content.firstEnglishExample,
                secondExample: snapshot.content.secondEnglishExample
            )
            guard !formatted.text.isEmpty else { continue }

            if let spoilerGuard, spoilerGuard.containsSpoiler(in: formatted.text) {
                let candidateFirst = !formatted.firstPair.isEmpty ? formatted.firstPair : latestFirstSentence
                let salvage = !candidateFirst.isEmpty && !spoilerGuard.containsSpoiler(in: candidateFirst)
                    ? candidateFirst
                    : nil
                throw SpoilerLeakError(cleanPartialContent: salvage)
            }

            latestContent = formatted.text
            latestSentenceCount = formatted.pairCount
            if !formatted.firstPair.isEmpty {
                latestFirstSentence = formatted.firstPair
            }

            let now = clock.now
            if now - lastUIUpdate >= Self.streamUpdateInterval {
                lastUIUpdate = now
                updateMessage(id: assistantMessageID) { message in
                    message.text = latestContent
                }
            }
        }
        return StreamResult(content: latestContent, shouldCache: latestSentenceCount >= 2)
    }

    private func streamPlainTextAnswer(
        session: LanguageModelSession,
        promptText: String,
        options: GenerationOptions,
        spoilerGuard: AssistantSpoilerGuard?,
        assistantMessageID: UUID
    ) async throws -> StreamResult {
        let clock = ContinuousClock()
        var lastUIUpdate = clock.now - Self.streamUpdateInterval
        var latestContent = ""

        let stream = session.streamResponse(to: Prompt(promptText), options: options)
        for try await snapshot in stream {
            if Task.isCancelled { break }
            let candidate = snapshot.content
            if let spoilerGuard, spoilerGuard.containsSpoiler(in: candidate) {
                throw SpoilerLeakError(cleanPartialContent: nil)
            }
            latestContent = candidate
            let now = clock.now
            if now - lastUIUpdate >= Self.streamUpdateInterval {
                lastUIUpdate = now
                updateMessage(id: assistantMessageID) { message in
                    message.text = latestContent
                }
            }
        }
        return StreamResult(content: latestContent, shouldCache: !latestContent.isEmpty)
    }

    private static func formatTurkishExamples(
        firstExample rawFirstExample: String?,
        firstTranslation rawFirstTranslation: String?,
        secondExample rawSecondExample: String?,
        secondTranslation rawSecondTranslation: String?
    ) -> (text: String, firstPair: String, pairCount: Int) {
        let firstEnglish = sanitizeExampleSentence(rawFirstExample)
        var firstTurkish = sanitizeTranslation(rawFirstTranslation)
        if !firstEnglish.isEmpty, firstTurkish.caseInsensitiveCompare(firstEnglish) == .orderedSame {
            firstTurkish = ""
        }

        var secondEnglish = sanitizeExampleSentence(rawSecondExample)
        var secondTurkish = sanitizeTranslation(rawSecondTranslation)
        if !firstEnglish.isEmpty, secondEnglish.caseInsensitiveCompare(firstEnglish) == .orderedSame {
            secondEnglish = ""
            secondTurkish = ""
        } else if !secondEnglish.isEmpty, secondTurkish.caseInsensitiveCompare(secondEnglish) == .orderedSame {
            secondTurkish = ""
        }

        let firstBlock = formatExampleBlock(english: firstEnglish, turkish: firstTurkish)
        let secondBlock = formatExampleBlock(english: secondEnglish, turkish: secondTurkish)

        var blocks: [String] = []
        if !firstBlock.isEmpty {
            blocks.append(firstBlock)
        }
        if !secondBlock.isEmpty {
            blocks.append(secondBlock)
        }

        return (
            text: blocks.joined(separator: "\n\n"),
            firstPair: firstBlock,
            pairCount: blocks.count
        )
    }

    private static func formatEnglishExamples(
        firstExample rawFirstExample: String?,
        secondExample rawSecondExample: String?
    ) -> (text: String, firstPair: String, pairCount: Int) {
        let firstEnglish = sanitizeExampleSentence(rawFirstExample)
        var secondEnglish = sanitizeExampleSentence(rawSecondExample)
        if !firstEnglish.isEmpty, secondEnglish.caseInsensitiveCompare(firstEnglish) == .orderedSame {
            secondEnglish = ""
        }

        var blocks: [String] = []
        if !firstEnglish.isEmpty {
            blocks.append(firstEnglish)
        }
        if !secondEnglish.isEmpty {
            blocks.append(secondEnglish)
        }

        return (
            text: blocks.joined(separator: "\n\n"),
            firstPair: firstEnglish,
            pairCount: blocks.count
        )
    }

    private static func formatExampleBlock(english: String, turkish: String) -> String {
        if !english.isEmpty {
            if !turkish.isEmpty {
                return "\(english)\n*(\(turkish))*"
            }
            return english
        }
        if !turkish.isEmpty {
            return "*(\(turkish))*"
        }
        return ""
    }

    private static func sanitizeExampleSentence(_ raw: String?) -> String {
        sanitizeField(
            raw,
            strippingPrefixes: [
                "örnek 1:", "ornek 1:", "örnek 2:", "ornek 2:",
                "örnek cümle 1:", "ornek cumle 1:", "örnek cümle 2:", "ornek cumle 2:",
                "örnek cümle:", "ornek cumle:", "örnek:", "ornek:",
                "example 1:", "example 2:", "example sentence 1:", "example sentence 2:",
                "example sentence:", "example:",
                "1.", "2.", "1)", "2)", "-", "•",
            ],
            stripAsterisks: true
        )
    }

    private static func sanitizeTranslation(_ raw: String?) -> String {
        sanitizeField(
            raw,
            strippingPrefixes: [
                "çeviri 1:", "ceviri 1:", "çeviri 2:", "ceviri 2:",
                "türkçe çeviri 1:", "turkce ceviri 1:", "türkçe çeviri 2:", "turkce ceviri 2:",
                "türkçe çeviri:", "turkce ceviri:", "türkçesi:", "turkcesi:",
                "çeviri:", "ceviri:",
                "translation 1:", "translation 2:", "translation:",
                "1.", "2.", "1)", "2)", "-", "•",
            ],
            stripAsterisks: true,
            stripOuterParentheses: true
        )
    }

    private static func sanitizeField(
        _ raw: String?,
        strippingPrefixes prefixes: [String],
        stripAsterisks: Bool = false,
        stripOuterParentheses: Bool = false
    ) -> String {
        guard let raw else { return "" }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if stripAsterisks {
            text = text.replacing("*", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if stripOuterParentheses, text.hasPrefix("("), text.hasSuffix(")"), text.count >= 2 {
            text = String(text.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.count >= 2,
           (text.hasPrefix("\"") && text.hasSuffix("\""))
            || (text.hasPrefix("“") && text.hasSuffix("”")) {
            text = String(text.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let lower = text.lowercased()
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        if stripOuterParentheses, text.hasPrefix("("), text.hasSuffix(")"), text.count >= 2 {
            text = String(text.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if stripAsterisks {
            text = text.replacing("*", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private func cachedLookup(for lookup: AssistantTermLookup) -> (key: String, entry: CachedAssistantAnswer)? {
        let primaryLanguage = preferredLanguageCode
        let primaryKey = termCacheKey(for: lookup, languageCode: primaryLanguage)
        if let entry = answerCache.entry(for: primaryKey, promptVersion: Self.cachePromptVersion) {
            return (primaryKey, entry)
        }

        if !availability.isReady {
            let alternateLanguage = primaryLanguage == "tr" ? "en" : "tr"
            let alternateKey = termCacheKey(for: lookup, languageCode: alternateLanguage)
            if let entry = answerCache.entry(for: alternateKey, promptVersion: Self.cachePromptVersion) {
                return (alternateKey, entry)
            }
        }

        return nil
    }

    private func termCacheKey(for lookup: AssistantTermLookup, languageCode: String) -> String {
        AssistantQueryNormalizer.cacheKey(for: lookup, languageCode: languageCode)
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
        matchedLookup: AssistantTermLookup?,
        cachedFollowUpContext: CachedExchangeContext?,
        useStructuredOutput: Bool,
        includeSiblingReference: Bool
    ) -> String {
        if let lookup = matchedLookup {
            let term = lookup.term
            let siblingRefs = includeSiblingReference
                ? lookup.siblingTerms.prefix(3).map { "\"\($0.raw)\"" }.joined(separator: ", ")
                : ""

            if prefersTurkishInstructions {
                let contextNote = term.hint.map { " yalnızca \"\($0)\" bağlamında" } ?? ""
                let senseLockLine = siblingRefs.isEmpty
                    ? ""
                    : "\nGizli anlam referansı (yalnızca anlamı ve sözcük türünü kilitlemek için; çıktıda ASLA kullanma): \(siblingRefs)."
                let senseRule = siblingRefs.isEmpty
                    ? "Her iki cümle de \"\(term.word)\" ifadesini doğal ve net bağlamda kullansın."
                    : "Her iki cümlede de \"\(term.word)\" ifadesini gizli anlam referansıyla birebir aynı anlamda ve aynı sözcük türünde (isimse isim, fiilse fiil, sıfatsa sıfat) kullan."

                if useStructuredOutput {
                    return """
                        İngilizce "\(term.word)" ifadesini\(contextNote) kullanarak 2 farklı, kısa ve doğal İngilizce örnek cümle ile her birinin Türkçe çevirisini yaz.\(senseLockLine)
                        Kurallar:
                        - Kelime anlamı veya sözlük tanımı yazma.
                        - \(senseRule)
                        - Gizli referans kelimelerini, türevlerini veya başka İngilizce eş anlamlıları çıktıda KESİNLİKLE yazma.
                        """
                }

                return """
                    İngilizce "\(term.word)" ifadesini\(contextNote) kullanarak 2 farklı, kısa ve doğal İngilizce örnek cümle ile her birinin Türkçe çevirisini yaz.\(senseLockLine)
                    Kelime anlamı, başlık veya ek açıklama yazma; gizli referans kelimelerini ve başka İngilizce eş anlamlıları KESİNLİKLE yazma.
                    \(senseRule)
                    Sadece şu biçimi kullan:
                    <1. kısa İngilizce cümle>
                    *(<1. cümlenin Türkçe çevirisi>)*

                    <2. kısa İngilizce cümle>
                    *(<2. cümlenin Türkçe çevirisi>)*
                    """
            }

            let contextNote = term.hint.map { " only in the context of \"\($0)\"" } ?? ""
            let senseLockLine = siblingRefs.isEmpty
                ? ""
                : "\nHidden sense reference (use ONLY to match exact meaning and part of speech — NEVER output these words): \(siblingRefs)."
            let senseRule = siblingRefs.isEmpty
                ? "Both sentences should show \"\(term.word)\" in clear, natural contexts."
                : "Both sentences must use \"\(term.word)\" with the exact same meaning and part of speech as the hidden reference."

            if useStructuredOutput {
                return """
                    Write 2 different short natural English example sentences using "\(term.word)"\(contextNote).\(senseLockLine)
                    Rules:
                    - Do not write a definition; give only 2 example sentences.
                    - \(senseRule)
                    - Never include any hidden reference word, its inflections, or any English synonym.
                    """
            }

            return """
                Write 2 different short natural English example sentences using "\(term.word)"\(contextNote).\(senseLockLine)
                Do not write a definition, title, or filler. Never include any hidden reference word or English synonym.
                \(senseRule)
                Output only the two sentences separated by a blank line.
                """
        }

        if let prior = cachedFollowUpContext {
            if prefersTurkishInstructions {
                return """
                    Az önce sorulan ifade: "\(prior.lookup.term.raw)"
                    Verilen örnekler:
                    \(prior.answer)

                    Takip sorusu: \(rawInput)
                    En fazla 2 kısa cümleyle, gereksiz giriş yapmadan, İngilizce eş anlamlı vermeden cevap ver. Örnek istenirse önce kısa bir İngilizce cümle, altına parantez içinde Türkçe çevirisini yaz.
                    """
            }

            return """
                Previous term: "\(prior.lookup.term.raw)"
                Previous examples:
                \(prior.answer)

                Follow-up: \(rawInput)
                Reply in at most 2 short sentences without listing English synonyms.
                """
        }

        if prefersTurkishInstructions {
            return "\(rawInput)\n(En fazla 2 kısa cümleyle, gereksiz giriş yapmadan, İngilizce eş anlamlı vermeden cevap ver. Örnek istenirse önce kısa bir İngilizce cümle, altına parantez içinde Türkçe çevirisini yaz.)"
        }
        return "Answer in at most 2 short sentences without listing synonyms: \(rawInput)"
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
        Sen İngilizce kelimeleri bağlam içinde öğreten sade bir asistansın.
        Kelime anlamı, sözlük tanımı, giriş cümlesi veya başlık yazma; yalnızca sorulan İngilizce ifadeyi içeren 2 farklı kısa, doğal İngilizce örnek cümle ve her birinin altına Türkçe çevirisini ver.
        Parantez içinde bağlam veya gizli anlam referansı verildiyse, her iki cümlede de ifadeyi kesinlikle o anlamda ve aynı sözcük türünde (isimse isim, fiilse fiil, sıfatsa sıfat) kullan.
        Oyun spoyleri olmaması için gizli anlam referansındaki kelimeleri, türevlerini ve başka İngilizce eş anlamlıları çıktıda KESİNLİKLE yazma; yalnızca sorulan ifadenin kendisini kullan.
        Örnek çıktı ("charge", gizli referans: "fee" için):
        - firstEnglishExample: The museum lowered its entrance charge for students.
        - firstTurkishTranslation: Müze öğrenciler için giriş ücretini düşürdü.
        - secondEnglishExample: There is no extra charge for online delivery.
        - secondTurkishTranslation: Çevrim içi teslimat için ek ücret yoktur.
        """

    private static let minimalTurkishInstructions = """
        Sen sade bir İngilizce örnek cümle asistanısın.
        Kelime anlamı yazma; yalnızca sorulan İngilizce ifadeyi içeren 2 farklı kısa İngilizce örnek cümle ve Türkçe çevirilerini ver. İngilizce eş anlamlı kelime yazma.
        """

    private static let englishFallbackInstructions = """
        You are a concise English vocabulary assistant.
        Never write a definition, title, or filler. Give only 2 different short natural English example sentences using the exact requested word or phrase.
        If a context hint or hidden sense reference is provided, both sentences must strictly match that exact sense and part of speech.
        To avoid game spoilers, never output any hidden reference word, its inflections, or any English synonym.
        Example ("charge", hidden reference: "fee"):
        - firstEnglishExample: The museum lowered its entrance charge for students.
        - secondEnglishExample: There is no extra charge for online delivery.
        """

    private static let minimalEnglishInstructions = """
        You are a concise English example assistant. Give only 2 short English example sentences using the requested term, without definitions, synonyms, or filler.
        """
}

@Generable
fileprivate nonisolated struct TurkishTermExamples {
    @Guide(description: "First short natural English sentence (6 to 12 words) using the exact requested English word or phrase in the target sense. Strictly in English, never Turkish, and never include any forbidden synonym.")
    var firstEnglishExample: String

    @Guide(description: "Short natural Turkish translation of firstEnglishExample. Strictly in Turkish, without parentheses or labels.")
    var firstTurkishTranslation: String

    @Guide(description: "Second short natural English sentence (6 to 12 words) in a different context using the exact requested English word or phrase in the exact same sense. Strictly in English, never Turkish, and never include any forbidden synonym.")
    var secondEnglishExample: String

    @Guide(description: "Short natural Turkish translation of secondEnglishExample. Strictly in Turkish, without parentheses or labels.")
    var secondTurkishTranslation: String
}

@Generable
fileprivate nonisolated struct EnglishTermExamples {
    @Guide(description: "First short natural English sentence (6 to 12 words) using the exact requested English word or phrase in the target sense. Never include any definition or forbidden synonym.")
    var firstEnglishExample: String

    @Guide(description: "Second short natural English sentence (6 to 12 words) in a different context using the exact requested English word or phrase in the same sense. Never include any definition or forbidden synonym.")
    var secondEnglishExample: String
}
