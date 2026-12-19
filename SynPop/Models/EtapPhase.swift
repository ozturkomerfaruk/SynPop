import Foundation

enum EtapPhase: Equatable {
    case match
    case matchMistakeReview
    case quiz
    case quizMistakeReview

    var mode: GameMode {
        switch self {
        case .match: .match
        case .matchMistakeReview: .review
        case .quiz: .quiz
        case .quizMistakeReview: .review
        }
    }

    var isMatchStage: Bool {
        self == .match || self == .matchMistakeReview
    }
}
