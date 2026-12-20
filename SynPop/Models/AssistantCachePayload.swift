import Foundation

nonisolated struct AssistantCachePayload: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let entries: [String: CachedAssistantAnswer]
}
