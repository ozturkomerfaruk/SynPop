import Foundation

struct AssistantMessage: Identifiable, Equatable, Sendable {
    let id: UUID
    let role: AssistantRole
    var text: String
    var isStreaming: Bool
    var isError: Bool
    var fallbackQuery: String?
    let timestamp: Date

    init(
        id: UUID = UUID(),
        role: AssistantRole,
        text: String,
        isStreaming: Bool = false,
        isError: Bool = false,
        fallbackQuery: String? = nil,
        timestamp: Date = .now
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.isStreaming = isStreaming
        self.isError = isError
        self.fallbackQuery = fallbackQuery
        self.timestamp = timestamp
    }
}
