import Foundation

struct LevelEtap: Identifiable, Equatable {
    let id: UUID
    let number: Int
    let groups: [SynonymGroup]
    let matchPhases: [MatchStageData]
    let quizQuestionCount: Int
    let oddOneOutQuestionCount: Int

    init(
        number: Int,
        groups: [SynonymGroup],
        matchPhases: [MatchStageData],
        quizQuestionCount: Int,
        oddOneOutQuestionCount: Int = 0
    ) {
        self.id = UUID()
        self.number = number
        self.groups = groups
        self.matchPhases = matchPhases
        self.quizQuestionCount = quizQuestionCount
        self.oddOneOutQuestionCount = oddOneOutQuestionCount
    }

    var matchPairCount: Int {
        matchPhases.reduce(0) { $0 + $1.pairs.count }
    }

    var baseStepCount: Int {
        matchPairCount + quizQuestionCount + oddOneOutQuestionCount
    }
}
