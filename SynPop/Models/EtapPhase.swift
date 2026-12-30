import Foundation

enum EtapPhase: Equatable {
    case flashcard
    case flashcardSummary
    case match
    case matchMistakeReview
    case quiz
    case quizMistakeReview
    case oddOneOut
    case oddOneOutMistakeReview
    case groupFind
    case groupFindMistakeReview

    var mode: GameMode {
        switch self {
        case .flashcard: .flashcard
        case .flashcardSummary: .basket
        case .match: .match
        case .matchMistakeReview: .review
        case .quiz: .quiz
        case .quizMistakeReview: .review
        case .oddOneOut: .oddOneOut
        case .oddOneOutMistakeReview: .review
        case .groupFind: .groupFind
        case .groupFindMistakeReview: .review
        }
    }

    var isFlashcardStage: Bool {
        self == .flashcard || self == .flashcardSummary
    }

    var isMatchStage: Bool {
        self == .match || self == .matchMistakeReview
    }

    var isOddOneOutStage: Bool {
        self == .oddOneOut || self == .oddOneOutMistakeReview
    }

    var isGroupFindStage: Bool {
        self == .groupFind || self == .groupFindMistakeReview
    }
}
