import Foundation

struct ActiveLevelSession: Identifiable, Hashable {
    let id: UUID
    let level: GameLevel
    let checkpoint: LevelCheckpoint?

    init(level: GameLevel, checkpoint: LevelCheckpoint? = nil) {
        self.id = UUID()
        self.level = level
        self.checkpoint = checkpoint
    }
}
