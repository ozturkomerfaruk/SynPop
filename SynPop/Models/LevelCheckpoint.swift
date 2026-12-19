import Foundation

struct LevelCheckpoint: Codable, Hashable {
    let levelNumber: Int
    let roundGroupIDs: [[String]]
    let completedEtapCount: Int
    let levelMistakeGroupIDs: [String]
    let completedSteps: Int
    let mistakes: Int
    let maxStreak: Int
    let streak: Int

    var totalEtapCount: Int {
        roundGroupIDs.count
    }

    var nextEtapNumber: Int {
        min(totalEtapCount, completedEtapCount + 1)
    }
}
