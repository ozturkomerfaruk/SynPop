import Foundation

struct AssistantContextKey: Equatable {
    let sessionID: UUID
    let etapIndex: Int
    let phase: EtapPhase
    let isLevelComplete: Bool
    let stageID: UUID?
    let visibleTileIDs: [UUID]
}
