import Foundation

struct AssistantMessage: Identifiable, Equatable, Sendable {
    let id: UUID
    let role: AssistantRole
    var text: String
    var isStreaming: Bool
    var isError: Bool
    var fallbackQuery: String?
    var isCached: Bool
    var isEnglishFallback: Bool
    var lookup: AssistantTermLookup?
    var cacheKey: String?
    let timestamp: Date

    var lookupRawTerm: String? {
        lookup?.term.raw
    }

    init(
        id: UUID = UUID(),
        role: AssistantRole,
        text: String,
        isStreaming: Bool = false,
        isError: Bool = false,
        fallbackQuery: String? = nil,
        isCached: Bool = false,
        isEnglishFallback: Bool = false,
        lookup: AssistantTermLookup? = nil,
        lookupRawTerm: String? = nil,
        cacheKey: String? = nil,
        timestamp: Date = .now
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.isStreaming = isStreaming
        self.isError = isError
        self.fallbackQuery = fallbackQuery
        self.isCached = isCached
        self.isEnglishFallback = isEnglishFallback
        self.lookup = lookup ?? lookupRawTerm.map { AssistantTermLookup(term: SynonymTerm(raw: $0)) }
        self.cacheKey = cacheKey
        self.timestamp = timestamp
    }
}
