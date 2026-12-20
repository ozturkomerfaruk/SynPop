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
}
