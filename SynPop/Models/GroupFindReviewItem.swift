import Foundation

struct GroupFindReviewItem: Identifiable, Equatable {
    let id: String
    let group: SynonymGroup
    var requiredCleanHits: Int
    var cleanHits: Int

    var isMastered: Bool {
        cleanHits >= requiredCleanHits
    }
}
