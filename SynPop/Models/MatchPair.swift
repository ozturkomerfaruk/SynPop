import Foundation

struct MatchPair: Identifiable, Equatable {
    let id: String
    let group: SynonymGroup
    let first: MatchTile
    let second: MatchTile

    init(group: SynonymGroup, first: MatchTile, second: MatchTile) {
        self.id = group.id
        self.group = group
        self.first = first
        self.second = second
    }
}
