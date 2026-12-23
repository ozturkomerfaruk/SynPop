import Foundation

enum EtapPhase: Equatable {
    case match
    case matchMistakeReview
    case quiz
    case quizMistakeReview
    case oddOneOut
    case oddOneOutMistakeReview

    var mode: GameMode {
        switch self {
        case .match: .match
        case .matchMistakeReview: .review
        case .quiz: .quiz
        case .quizMistakeReview: .review
        case .oddOneOut: .oddOneOut
        case .oddOneOutMistakeReview: .review
        }
    }

    var isMatchStage: Bool {
        self == .match || self == .matchMistakeReview
    }

    var isOddOneOutStage: Bool {
        self == .oddOneOut || self == .oddOneOutMistakeReview
    }
}
