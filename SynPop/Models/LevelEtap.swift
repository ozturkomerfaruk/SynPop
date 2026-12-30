import Foundation

struct LevelEtap: Identifiable, Equatable {
    let id: UUID
    let number: Int
    /// Immutable full slice of groups belonging to this etap (used for flashcard screening,
    /// distractor/intruder pools, and checkpoint validation).
    let allGroups: [SynonymGroup]
    /// Active practice groups played in Match/Quiz/Odd-One-Out/Group-Find (equals `allGroups`
    /// in Daily, or the flashcard "Bilmiyorum" basket subset in normal levels).
    let groups: [SynonymGroup]
    let matchPhases: [MatchStageData]
    let quizQuestionCount: Int
    let quizPhaseCount: Int
    let oddOneOutQuestionCount: Int
    let oddOneOutPhaseCount: Int
    let groupFindQuestionCount: Int
    let groupFindPhaseCount: Int

    init(
        number: Int,
        allGroups: [SynonymGroup]? = nil,
        groups: [SynonymGroup],
        matchPhases: [MatchStageData],
        quizQuestionCount: Int,
        quizPhaseCount: Int? = nil,
        oddOneOutQuestionCount: Int = 0,
        oddOneOutPhaseCount: Int? = nil,
        groupFindQuestionCount: Int = 0,
        groupFindPhaseCount: Int? = nil
    ) {
        self.id = UUID()
        self.number = number
        self.allGroups = allGroups ?? groups
        self.groups = groups
        self.matchPhases = matchPhases
        self.quizQuestionCount = quizQuestionCount
        self.quizPhaseCount = quizPhaseCount ?? (quizQuestionCount > 0 ? max(1, matchPhases.count) : 0)
        self.oddOneOutQuestionCount = oddOneOutQuestionCount
        self.oddOneOutPhaseCount = oddOneOutPhaseCount ?? (oddOneOutQuestionCount > 0 ? max(1, matchPhases.count) : 0)
        self.groupFindQuestionCount = groupFindQuestionCount
        self.groupFindPhaseCount = groupFindPhaseCount ?? (groupFindQuestionCount > 0 ? 1 : 0)
    }

    var matchPhaseCount: Int {
        matchPhases.count
    }

    var totalPhaseCount: Int {
        matchPhaseCount + quizPhaseCount + oddOneOutPhaseCount + groupFindPhaseCount
    }

    var matchPairCount: Int {
        matchPhases.reduce(0) { $0 + $1.pairs.count }
    }

    var baseStepCount: Int {
        matchPairCount + quizQuestionCount + oddOneOutQuestionCount + groupFindQuestionCount
    }
}
