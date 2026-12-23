import Foundation

struct MatchPair: Identifiable, Equatable {
    let id: UUID
    let pairKey: String
    let group: SynonymGroup
    let first: MatchTile
    let second: MatchTile

    init(id: UUID = UUID(), group: SynonymGroup, first: MatchTile, second: MatchTile) {
        self.id = id
        self.pairKey = Self.makePairKey(groupID: group.id, first: first.term, second: second.term)
        self.group = group
        self.first = first
        self.second = second
    }

    static func makePairKey(groupID: String, first: SynonymTerm, second: SynonymTerm) -> String {
        let a = first.normalizedFull
        let b = second.normalizedFull
        let ordered = a <= b ? "\(a)|\(b)" : "\(b)|\(a)"
        return "\(groupID)::\(ordered)"
    }
}
