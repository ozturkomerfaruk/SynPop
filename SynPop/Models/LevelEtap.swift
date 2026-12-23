import Foundation

struct LevelEtap: Identifiable, Equatable {
    let id: UUID
    let number: Int
    let groups: [SynonymGroup]
    let matchData: MatchStageData
    let quizQuestionCount: Int
    let oddOneOutQuestionCount: Int

    init(
        number: Int,
        groups: [SynonymGroup],
        matchData: MatchStageData,
        quizQuestionCount: Int,
        oddOneOutQuestionCount: Int = 0
    ) {
        self.id = UUID()
        self.number = number
        self.groups = groups
        self.matchData = matchData
        self.quizQuestionCount = quizQuestionCount
        self.oddOneOutQuestionCount = oddOneOutQuestionCount
    }

    var baseStepCount: Int {
        matchData.pairs.count + quizQuestionCount + oddOneOutQuestionCount
    }
}
