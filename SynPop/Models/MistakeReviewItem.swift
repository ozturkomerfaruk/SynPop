import Foundation

struct MistakeReviewItem: Identifiable, Equatable {
    let id: String
    let group: SynonymGroup
    let firstTerm: SynonymTerm
    let secondTerm: SynonymTerm
    var preferredPromptID: String?
    var requiredCleanHits: Int
    var cleanHits: Int

    var isMastered: Bool {
        cleanHits >= requiredCleanHits
    }
}
