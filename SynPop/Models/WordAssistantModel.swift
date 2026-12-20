import Foundation
import FoundationModels
import Observation

@Observable
@MainActor
final class WordAssistantModel {
    private static let maxTurnsPerSession = 4
    private static let maxCachedTermAnswers = 100
    private static let defaultMaxResponseTokens = 160
    private static let warmMaxResponseTokens = 110
    private static let streamUpdateInterval: Duration = .milliseconds(80)

    private(set) var messages: [AssistantMessage] = []
    private(set) var isGenerating = false
    private(set) var availability: AssistantAvailability = .ready
    private(set) var usesEnglishFallbackMode = false

    private let model: SystemLanguageModel
    private let isPreviewInstance: Bool
    private let thermalStateProvider: () -> ProcessInfo.ThermalState
    private var session: LanguageModelSession?
    private var sessionTurnCount = 0
    private var cachedTermAnswers: [String: String] = [:]
    private var activeTask: Task<Void, Never>?
    private var activeGenerationID: UUID?
    private var hasCheckedAvailability = false
    private var prefersTurkishInstructions = true
    private var lastContextKey: AssistantContextKey?

    init(
        model: SystemLanguageModel = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        ),
        thermalStateProvider: @escaping () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
    ) {
        self.model = model
        self.isPreviewInstance = false
        self.thermalStateProvider = thermalStateProvider
    }

    init(
        previewMessages: [AssistantMessage],
        previewAvailability: AssistantAvailability = .ready,
        usesEnglishFallbackMode: Bool = false,
        thermalStateProvider: @escaping () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
    ) {
        self.model = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        )
        self.isPreviewInstance = true
        self.thermalStateProvider = thermalStateProvider
        self.messages = previewMessages
        self.availability = previewAvailability
        self.usesEnglishFallbackMode = usesEnglishFallbackMode
        self.hasCheckedAvailability = true
    }

    func refreshAvailability() {
        guard !isPreviewInstance else { return }
        let snapshot = Self.readAvailabilitySnapshot(for: model)
        hasCheckedAvailability = true
        applyAvailabilitySnapshot(snapshot)
    }

    func prepareSession() async {
        guard !isPreviewInstance else { return }
        await refreshAvailabilityAsync()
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

    func askTerm(_ term: SynonymTerm) {
        guard !isGenerating else { return }

        let displayText = "\"\(term.raw)\" ne demek?"
        let cacheKey = termCacheKey(for: term)

        if let cachedAnswer = cachedTermAnswers[cacheKey] {
            messages.append(AssistantMessage(role: .user, text: displayText))
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: cachedAnswer,
                    fallbackQuery: term.word
                )
            )
            return
        }

        submit(
            displayText: displayText,
            rawInput: term.raw,
            matchedTerm: term,
            cacheKey: cacheKey
        )
    }

    func send(_ rawInput: String) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        submit(displayText: trimmed, rawInput: trimmed, matchedTerm: nil, cacheKey: nil)
    }

    func stopGenerating() {
        activeTask?.cancel()
        activeTask = nil
        activeGenerationID = nil
        isGenerating = false

        if let index = messages.indices.last, messages[index].isStreaming {
            messages[index].isStreaming = false
            if messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                messages.remove(at: index)
            }
        }
    }

    func releaseSession() {
        stopGenerating()
        session = nil
        sessionTurnCount = 0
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
        cachedTermAnswers.removeAll()
    }

    private func clearActiveChatState() {
        activeTask?.cancel()
        activeTask = nil
        activeGenerationID = nil
        isGenerating = false
        messages.removeAll()
        session = nil
        sessionTurnCount = 0
    }

    private func submit(
        displayText: String,
        rawInput: String,
        matchedTerm: SynonymTerm?,
        cacheKey: String?
    ) {
        guard !isGenerating else { return }

        if isPreviewInstance {
            messages.append(AssistantMessage(role: .user, text: displayText))
            messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: "**Anlamı:** Önizleme modunda örnek açıklamadır.\n\n**Örnek:** *Practice makes vocabulary stick.*\n*(Pratik yapmak kelimelerin kalıcı olmasını sağlar.)*"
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

        // Start each vocabulary chip lookup with a clean session so older words
        // don't bloat the KV cache, while keeping the latest word available for a follow-up.
        if matchedTerm != nil || sessionTurnCount >= Self.maxTurnsPerSession {
            session = nil
            sessionTurnCount = 0
        }

        let userMessage = AssistantMessage(role: .user, text: displayText)
        let placeholder = AssistantMessage(
            role: .assistant,
            text: "",
            isStreaming: true,
            fallbackQuery: fallbackWord
        )
        messages.append(userMessage)
        messages.append(placeholder)

        let assistantMessageID = placeholder.id
        let generationID = UUID()
        let allowedRetries = thermalState == .serious ? 0 : 1
        activeGenerationID = generationID
        isGenerating = true

        activeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeGenerationID == generationID {
                    self.isGenerating = false
                    self.activeTask = nil
                    self.activeGenerationID = nil
                }
            }

            if !self.hasCheckedAvailability {
                await self.refreshAvailabilityAsync()
            }

            guard !Task.isCancelled else {
                self.finalizeMessage(id: assistantMessageID, removeIfEmpty: true)
                return
            }

            guard self.availability.isReady else {
                self.failMessage(
                    id: assistantMessageID,
                    text: "Cihaz içi yapay zeka modeli şu an hazır değil. Aşağıdan çevrimdışı çeviriye bakabilirsin."
                )
                return
            }

            await self.streamAnswer(
                rawInput: rawInput,
                matchedTerm: matchedTerm,
                cacheKey: cacheKey,
                assistantMessageID: assistantMessageID,
                remainingRetries: allowedRetries
            )
        }
    }

    private func streamAnswer(
        rawInput: String,
        matchedTerm: SynonymTerm?,
        cacheKey: String?,
        assistantMessageID: UUID,
        remainingRetries: Int,
        overridePrompt: String? = nil,
        overrideSession: LanguageModelSession? = nil
    ) async {
        let activeSession = overrideSession ?? ensureSession()
        let promptText = overridePrompt ?? buildPrompt(rawInput: rawInput, matchedTerm: matchedTerm)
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
                updateMessage(id: assistantMessageID) { message in
                    message.text = latestContent
                }
                if let cacheKey {
                    storeCachedAnswer(latestContent, for: cacheKey)
                }
                if overrideSession == nil {
                    sessionTurnCount += 1
                }
            }

            finalizeMessage(id: assistantMessageID, removeIfEmpty: Task.isCancelled)
        } catch is CancellationError {
            finalizeMessage(id: assistantMessageID, removeIfEmpty: true)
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
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1
                    )
                    return
                }
                failMessage(
                    id: assistantMessageID,
                    text: "Sohbet geçmişi doldu. Üstten sohbeti temizleyip tekrar sorabilirsin."
                )

            case .unsupportedLanguageOrLocale:
                if remainingRetries > 0 && prefersTurkishInstructions {
                    prefersTurkishInstructions = false
                    usesEnglishFallbackMode = true
                    session = nil
                    sessionTurnCount = 0
                    clearMessageText(id: assistantMessageID)
                    await streamAnswer(
                        rawInput: rawInput,
                        matchedTerm: matchedTerm,
                        cacheKey: matchedTerm.map { termCacheKey(for: $0) },
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1
                    )
                    return
                }
                failMessage(
                    id: assistantMessageID,
                    text: "Cihazdaki yerel model bu dili desteklemiyor. Aşağıdan çevrimdışı çeviriyle bakabilirsin."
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
                        assistantMessageID: assistantMessageID,
                        remainingRetries: remainingRetries - 1,
                        overridePrompt: neutralPrompt,
                        overrideSession: cleanSession
                    )
                    return
                }
                failMessage(
                    id: assistantMessageID,
                    text: "Yerel model bu kelimeye filtre nedeniyle yanıt vermedi. Aşağıdan çevrimdışı çeviriye bakabilirsin."
                )

            case .rateLimited:
                failMessage(
                    id: assistantMessageID,
                    text: "Yerel model şu an yoğun. Birkaç saniye bekleyip tekrar dene."
                )

            case .timeout:
                failMessage(
                    id: assistantMessageID,
                    text: "Yanıt süresi doldu. Lütfen tekrar dene."
                )

            default:
                failMessage(
                    id: assistantMessageID,
                    text: "Yerel modelden yanıt alınamadı. Aşağıdan çevrimdışı çeviriyle bakabilirsin."
                )
            }
        } catch let error as LanguageModelSession.Error {
            switch error {
            case .concurrentRequests, .transcriptMutationWhileResponding:
                failMessage(
                    id: assistantMessageID,
                    text: "Önceki yanıt henüz tamamlanmadı. Kısa bir an bekleyip tekrar dene."
                )
            @unknown default:
                failMessage(
                    id: assistantMessageID,
                    text: "Oturum hatası oluştu. Lütfen tekrar dene."
                )
            }
        } catch let error as SystemLanguageModel.Error {
            switch error {
            case .assetsUnavailable:
                await refreshAvailabilityAsync()
                failMessage(
                    id: assistantMessageID,
                    text: "Cihaz içi yapay zeka modeli şu an hazır değil."
                )
            @unknown default:
                failMessage(
                    id: assistantMessageID,
                    text: "Yerel model şu an kullanılamıyor."
                )
            }
        } catch {
            failMessage(
                id: assistantMessageID,
                text: "Yanıt oluşturulurken bir sorun oluştu. Aşağıdan çevrimdışı çeviriyle bakabilirsin."
            )
        }
    }

    private func termCacheKey(for term: SynonymTerm) -> String {
        "\(prefersTurkishInstructions ? "tr" : "en")|\(term.normalizedFull)"
    }

    private func storeCachedAnswer(_ answer: String, for key: String) {
        if cachedTermAnswers.count >= Self.maxCachedTermAnswers {
            cachedTermAnswers.removeAll(keepingCapacity: true)
        }
        cachedTermAnswers[key] = answer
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

    private func buildPrompt(rawInput: String, matchedTerm: SynonymTerm?) -> String {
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

    private func finalizeMessage(id: UUID, removeIfEmpty: Bool = false) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].isStreaming = false
        if removeIfEmpty && messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            messages.remove(at: index)
        }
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
