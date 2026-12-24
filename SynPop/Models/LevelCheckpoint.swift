import Foundation

struct LevelCheckpoint: Codable, Hashable {
    enum Stage: String, Codable, Hashable {
        case match
        case quiz
        case oddOneOut

        var title: String {
            switch self {
            case .match: "Eşleştir"
            case .quiz: "Seç"
            case .oddOneOut: "Farklıyı At"
            }
        }

        var shortTitle: String {
            switch self {
            case .match: "Eşleştir"
            case .quiz: "Seç"
            case .oddOneOut: "Farklı"
            }
        }
    }

    struct SavedPair: Codable, Hashable {
        let groupID: String
        let firstRaw: String
        let secondRaw: String
    }

    let levelNumber: Int
    let roundGroupIDs: [[String]]
    let completedEtapCount: Int
    let completedSteps: Int
    let mistakes: Int
    let maxStreak: Int
    let streak: Int
    let resumeStage: Stage
    let resumeSubPhaseIndex: Int
    let stageSubPhaseCount: Int
    let savedStagePhases: [[SavedPair]]?

    init(
        levelNumber: Int,
        roundGroupIDs: [[String]],
        completedEtapCount: Int,
        completedSteps: Int,
        mistakes: Int,
        maxStreak: Int,
        streak: Int,
        resumeStage: Stage = .match,
        resumeSubPhaseIndex: Int = 0,
        stageSubPhaseCount: Int = 1,
        savedStagePhases: [[SavedPair]]? = nil
    ) {
        self.levelNumber = levelNumber
        self.roundGroupIDs = roundGroupIDs
        self.completedEtapCount = completedEtapCount
        self.completedSteps = completedSteps
        self.mistakes = mistakes
        self.maxStreak = maxStreak
        self.streak = streak
        self.resumeStage = resumeStage
        self.resumeSubPhaseIndex = max(0, resumeSubPhaseIndex)
        self.stageSubPhaseCount = max(1, stageSubPhaseCount)
        self.savedStagePhases = savedStagePhases
    }

    private enum CodingKeys: String, CodingKey {
        case levelNumber
        case roundGroupIDs
        case completedEtapCount
        case completedSteps
        case mistakes
        case maxStreak
        case streak
        case resumeStage
        case resumeSubPhaseIndex
        case stageSubPhaseCount
        case savedStagePhases
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        levelNumber = try container.decode(Int.self, forKey: .levelNumber)
        roundGroupIDs = try container.decode([[String]].self, forKey: .roundGroupIDs)
        completedEtapCount = try container.decode(Int.self, forKey: .completedEtapCount)
        completedSteps = try container.decode(Int.self, forKey: .completedSteps)
        mistakes = try container.decode(Int.self, forKey: .mistakes)
        maxStreak = try container.decode(Int.self, forKey: .maxStreak)
        streak = try container.decode(Int.self, forKey: .streak)
        resumeStage = try container.decodeIfPresent(Stage.self, forKey: .resumeStage) ?? .match
        resumeSubPhaseIndex = max(0, try container.decodeIfPresent(Int.self, forKey: .resumeSubPhaseIndex) ?? 0)
        stageSubPhaseCount = max(1, try container.decodeIfPresent(Int.self, forKey: .stageSubPhaseCount) ?? 1)
        savedStagePhases = try container.decodeIfPresent([[SavedPair]].self, forKey: .savedStagePhases)
    }

    var totalEtapCount: Int {
        roundGroupIDs.count
    }

    var nextEtapNumber: Int {
        min(totalEtapCount, completedEtapCount + 1)
    }

    var hasProgress: Bool {
        completedEtapCount > 0 || resumeStage != .match || resumeSubPhaseIndex > 0
    }

    var isAtEtapStart: Bool {
        resumeStage == .match && resumeSubPhaseIndex == 0
    }

    var nextSubPhaseNumber: Int {
        min(stageSubPhaseCount, resumeSubPhaseIndex + 1)
    }

    var resumeBadgeText: String {
        if isAtEtapStart {
            return "Etap \(nextEtapNumber)/\(totalEtapCount)"
        }

        if totalEtapCount <= 1 {
            if stageSubPhaseCount > 1 {
                return "\(resumeStage.shortTitle) \(nextSubPhaseNumber)/\(stageSubPhaseCount)"
            }
            return resumeStage.title
        }

        switch resumeStage {
        case .match:
            return "Etap \(nextEtapNumber) • Faz \(nextSubPhaseNumber)"
        case .quiz, .oddOneOut:
            if stageSubPhaseCount > 1 {
                return "Etap \(nextEtapNumber) • \(resumeStage.shortTitle) \(nextSubPhaseNumber)"
            }
            return "Etap \(nextEtapNumber) • \(resumeStage.shortTitle)"
        }
    }

    var resumeAccessibilityText: String {
        if isAtEtapStart {
            return "Etap \(nextEtapNumber)/\(totalEtapCount) devam et"
        }

        if stageSubPhaseCount > 1 {
            return "Etap \(nextEtapNumber)/\(totalEtapCount), \(resumeStage.title), Faz \(nextSubPhaseNumber)/\(stageSubPhaseCount) devam et"
        }

        return "Etap \(nextEtapNumber)/\(totalEtapCount), \(resumeStage.title) devam et"
    }
}
