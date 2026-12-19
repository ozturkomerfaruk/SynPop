import Foundation

struct MatchTile: Identifiable, Equatable {
    let id: UUID
    let groupID: String
    let term: SynonymTerm

    init(groupID: String, term: SynonymTerm) {
        self.id = UUID()
        self.groupID = groupID
        self.term = term
    }
}
