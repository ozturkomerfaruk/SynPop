import Foundation

nonisolated struct CachedAssistantAnswer: Codable, Equatable, Sendable {
    let answer: String
    let languageCode: String
    let promptVersion: Int
    var updatedAt: Date
    var lastAccessedAt: Date
}
