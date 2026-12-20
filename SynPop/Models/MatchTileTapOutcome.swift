import Foundation

enum MatchTileTapOutcome: Equatable {
    case ignored
    case selected(MatchTile)
    case deselected(MatchTile)
    case matched(MatchTile)
    case mismatched(MatchTile)

    var spokenTerm: SynonymTerm? {
        switch self {
        case .selected(let tile), .matched(let tile), .mismatched(let tile):
            tile.term
        case .ignored, .deselected:
            nil
        }
    }
}
