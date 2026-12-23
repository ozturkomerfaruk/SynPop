import Foundation

enum OddOneOutSelectionOutcome: Equatable {
    case ignored
    case wrong(SynonymTerm)
    case correct(SynonymTerm)
}
