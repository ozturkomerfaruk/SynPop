import Foundation

struct MatchTile: Identifiable, Equatable {
    let id: UUID
    let groupID: String
    let term: SynonymTerm
    let partnerTerm: SynonymTerm?

    init(groupID: String, term: SynonymTerm, partnerTerm: SynonymTerm? = nil) {
        self.id = UUID()
        self.groupID = groupID
        self.term = term
        self.partnerTerm = partnerTerm
    }
}
