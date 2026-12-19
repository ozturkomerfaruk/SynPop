import Foundation

struct LevelEtap: Identifiable, Equatable {
    let id: UUID
    let number: Int
    let groups: [SynonymGroup]
    let matchData: MatchStageData
    let quizQuestionCount: Int

    init(
        number: Int,
        groups: [SynonymGroup],
        matchData: MatchStageData,
        quizQuestionCount: Int
    ) {
        self.id = UUID()
        self.number = number
        self.groups = groups
        self.matchData = matchData
        self.quizQuestionCount = quizQuestionCount
    }

    var baseStepCount: Int {
        matchData.pairs.count + quizQuestionCount
    }
}
