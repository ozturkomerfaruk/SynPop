import Foundation

struct OddOneOutQuestion: Identifiable, Equatable {
    let id: UUID
    let groupID: String
    let synonymFirst: SynonymTerm
    let synonymSecond: SynonymTerm
    let oddTerm: SynonymTerm
    let cards: [SynonymTerm]

    init(
        groupID: String,
        synonymFirst: SynonymTerm,
        synonymSecond: SynonymTerm,
        oddTerm: SynonymTerm,
        cards: [SynonymTerm]
    ) {
        self.id = UUID()
        self.groupID = groupID
        self.synonymFirst = synonymFirst
        self.synonymSecond = synonymSecond
        self.oddTerm = oddTerm
        self.cards = cards
    }
}
