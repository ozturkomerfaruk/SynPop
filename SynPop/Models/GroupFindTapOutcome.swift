import Foundation

enum GroupFindTapOutcome: Equatable {
    case ignored
    case selected(SynonymTerm)
    case deselected(SynonymTerm)
}
