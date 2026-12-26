import CoreGraphics
import Foundation

struct LevelResetMenuTarget: Equatable {
    let level: GameLevel
    let isCompleted: Bool
    let isCurrentFrontier: Bool
    let stars: Int
    let accuracy: Int?
    let checkpoint: LevelCheckpoint?
    let cardFrame: CGRect

    var totalEtapCount: Int {
        max(1, WordLibrary.partitionIntoEtaps(level.groups).count)
    }

    var highestUnlockedEtapIndex: Int {
        if isCompleted {
            return totalEtapCount - 1
        }
        if let checkpoint {
            return min(totalEtapCount - 1, checkpoint.highestReachedEtapIndex)
        }
        return 0
    }

    var activeEtapIndex: Int? {
        guard let checkpoint else { return nil }
        return min(totalEtapCount - 1, max(0, checkpoint.completedEtapCount))
    }

    var showsEtapPicker: Bool {
        totalEtapCount > 1 && (isCompleted || highestUnlockedEtapIndex > 0)
    }

    var canResetCurrentEtapOnly: Bool {
        checkpoint?.canResetCurrentEtapOnly == true
    }

    var currentEtapNumber: Int? {
        guard let activeEtapIndex else { return nil }
        return activeEtapIndex + 1
    }
}
