import Foundation

struct MistakeReviewItem: Identifiable, Equatable {
    let group: SynonymGroup
    var requiredCleanHits: Int
    var cleanHits: Int
    var lastPromptID: String?

    var id: String { group.id }

    var isMastered: Bool {
        cleanHits >= requiredCleanHits
    }
}
