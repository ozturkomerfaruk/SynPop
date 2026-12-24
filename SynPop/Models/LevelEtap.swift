import Foundation

struct LevelEtap: Identifiable, Equatable {
    let id: UUID
    let number: Int
    let groups: [SynonymGroup]
    let matchPhases: [MatchStageData]
    let quizQuestionCount: Int
    let quizPhaseCount: Int
    let oddOneOutQuestionCount: Int
    let oddOneOutPhaseCount: Int

    init(
        number: Int,
        groups: [SynonymGroup],
        matchPhases: [MatchStageData],
        quizQuestionCount: Int,
        quizPhaseCount: Int? = nil,
        oddOneOutQuestionCount: Int = 0,
        oddOneOutPhaseCount: Int? = nil
    ) {
        self.id = UUID()
        self.number = number
        self.groups = groups
        self.matchPhases = matchPhases
        self.quizQuestionCount = quizQuestionCount
        self.quizPhaseCount = quizPhaseCount ?? (quizQuestionCount > 0 ? max(1, matchPhases.count) : 0)
        self.oddOneOutQuestionCount = oddOneOutQuestionCount
        self.oddOneOutPhaseCount = oddOneOutPhaseCount ?? (oddOneOutQuestionCount > 0 ? max(1, matchPhases.count) : 0)
    }

    var matchPhaseCount: Int {
        matchPhases.count
    }

    var totalPhaseCount: Int {
        matchPhaseCount + quizPhaseCount + oddOneOutPhaseCount
    }

    var matchPairCount: Int {
        matchPhases.reduce(0) { $0 + $1.pairs.count }
    }

    var baseStepCount: Int {
        matchPairCount + quizQuestionCount + oddOneOutQuestionCount
    }
}
