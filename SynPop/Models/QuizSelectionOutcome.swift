import Foundation

enum QuizSelectionOutcome: Equatable {
    case ignored
    case wrong(SynonymTerm)
    case correct(SynonymTerm, minimumDelayMilliseconds: Int)
}
