import Foundation

struct MistakeReviewItem: Identifiable, Equatable {
    let id: String
    let group: SynonymGroup
    let firstTerm: SynonymTerm
    let secondTerm: SynonymTerm
    var preferredInitialPromptID: String?
    var requiredCleanHits: Int
    var cleanHits: Int
    var lastPromptID: String?

    var isMastered: Bool {
        cleanHits >= requiredCleanHits
    }
}
