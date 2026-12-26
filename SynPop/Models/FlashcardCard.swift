import Foundation

nonisolated struct FlashcardCard: Identifiable, Hashable, Sendable {
    let id: UUID
    let group: SynonymGroup
    let frontTerm: SynonymTerm

    init(
        id: UUID = UUID(),
        group: SynonymGroup,
        frontTerm: SynonymTerm
    ) {
        self.id = id
        self.group = group
        self.frontTerm = frontTerm
    }

    var backSynonyms: [SynonymTerm] {
        group.terms.filter { $0.id != frontTerm.id }
    }
}
