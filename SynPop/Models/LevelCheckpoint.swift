import Foundation

struct LevelCheckpoint: Codable, Hashable {
    enum Stage: String, Codable, Hashable {
        case flashcard
        case flashcardSummary
        case match
        case quiz
        case oddOneOut

        var title: String {
            switch self {
            case .flashcard: "Kartlar"
            case .flashcardSummary: "Sepet"
            case .match: "Eşleştir"
            case .quiz: "Seç"
            case .oddOneOut: "Farklıyı At"
            }
        }

        var shortTitle: String {
            switch self {
            case .flashcard: "Kart"
            case .flashcardSummary: "Sepet"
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

    struct SavedFlashcard: Codable, Hashable {
        let groupID: String
        let frontRaw: String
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
    let flashcardRemainingCards: [SavedFlashcard]?
    let flashcardInitialCardCount: Int?
    let flashcardUnknownGroupIDs: [String]?
    let activeEtapPracticeGroupIDs: [String]?
    let levelKnownGroupCount: Int
    let levelPracticedGroupCount: Int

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
        savedStagePhases: [[SavedPair]]? = nil,
        flashcardRemainingCards: [SavedFlashcard]? = nil,
        flashcardInitialCardCount: Int? = nil,
        flashcardUnknownGroupIDs: [String]? = nil,
        activeEtapPracticeGroupIDs: [String]? = nil,
        levelKnownGroupCount: Int = 0,
        levelPracticedGroupCount: Int = 0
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
        self.flashcardRemainingCards = flashcardRemainingCards
        self.flashcardInitialCardCount = flashcardInitialCardCount
        self.flashcardUnknownGroupIDs = flashcardUnknownGroupIDs
        self.activeEtapPracticeGroupIDs = activeEtapPracticeGroupIDs
        self.levelKnownGroupCount = max(0, levelKnownGroupCount)
        self.levelPracticedGroupCount = max(0, levelPracticedGroupCount)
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
        case flashcardRemainingCards
        case flashcardInitialCardCount
        case flashcardUnknownGroupIDs
        case activeEtapPracticeGroupIDs
        case levelKnownGroupCount
        case levelPracticedGroupCount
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
        flashcardRemainingCards = try container.decodeIfPresent([SavedFlashcard].self, forKey: .flashcardRemainingCards)
        flashcardInitialCardCount = try container.decodeIfPresent(Int.self, forKey: .flashcardInitialCardCount)
        flashcardUnknownGroupIDs = try container.decodeIfPresent([String].self, forKey: .flashcardUnknownGroupIDs)
        activeEtapPracticeGroupIDs = try container.decodeIfPresent([String].self, forKey: .activeEtapPracticeGroupIDs)
        levelKnownGroupCount = max(0, try container.decodeIfPresent(Int.self, forKey: .levelKnownGroupCount) ?? 0)
        levelPracticedGroupCount = max(0, try container.decodeIfPresent(Int.self, forKey: .levelPracticedGroupCount) ?? 0)
    }

    var isDaily: Bool {
        levelNumber == GameLevel.dailyNumber
    }

    var totalEtapCount: Int {
        roundGroupIDs.count
    }

    var nextEtapNumber: Int {
        min(totalEtapCount, completedEtapCount + 1)
    }

    var hasProgress: Bool {
        if completedEtapCount > 0 { return true }
        if isDaily {
            return resumeStage != .match || resumeSubPhaseIndex > 0
        }
        switch resumeStage {
        case .flashcard:
            if let remaining = flashcardRemainingCards, let initial = flashcardInitialCardCount {
                return remaining.count < initial
            }
            return false
        case .flashcardSummary, .match, .quiz, .oddOneOut:
            return true
        }
    }

    var isAtEtapStart: Bool {
        if isDaily {
            return resumeStage == .match && resumeSubPhaseIndex == 0
        }
        switch resumeStage {
        case .flashcard:
            if let remaining = flashcardRemainingCards, let initial = flashcardInitialCardCount {
                return remaining.count >= initial
            }
            return true
        case .match:
            // Legacy pre-flashcard etap-start checkpoint on a normal level.
            return activeEtapPracticeGroupIDs == nil && resumeSubPhaseIndex == 0
        case .flashcardSummary, .quiz, .oddOneOut:
            return false
        }
    }

    var nextSubPhaseNumber: Int {
        min(stageSubPhaseCount, resumeSubPhaseIndex + 1)
    }

    private var flashcardDoneCount: Int? {
        guard let remaining = flashcardRemainingCards,
              let initial = flashcardInitialCardCount,
              initial > 0 else {
            return nil
        }
        return max(0, initial - remaining.count)
    }

    var resumeBadgeText: String {
        if isAtEtapStart {
            return "Etap \(nextEtapNumber)/\(totalEtapCount)"
        }

        if totalEtapCount <= 1 {
            switch resumeStage {
            case .flashcard:
                if let done = flashcardDoneCount, let initial = flashcardInitialCardCount {
                    return "Kart \(done)/\(initial)"
                }
                return "Kartlar"
            case .flashcardSummary:
                return "Sepet"
            case .match, .quiz, .oddOneOut:
                if stageSubPhaseCount > 1 {
                    return "\(resumeStage.shortTitle) \(nextSubPhaseNumber)/\(stageSubPhaseCount)"
                }
                return resumeStage.title
            }
        }

        switch resumeStage {
        case .flashcard:
            return "Etap \(nextEtapNumber) • Kart"
        case .flashcardSummary:
            return "Etap \(nextEtapNumber) • Sepet"
        case .match:
            if stageSubPhaseCount > 1 {
                return "Etap \(nextEtapNumber) • Faz \(nextSubPhaseNumber)"
            }
            return "Etap \(nextEtapNumber) • Eşleştir"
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

        switch resumeStage {
        case .flashcard:
            if let done = flashcardDoneCount, let initial = flashcardInitialCardCount {
                return "Etap \(nextEtapNumber)/\(totalEtapCount), Kartlar, \(done)/\(initial) devam et"
            }
            return "Etap \(nextEtapNumber)/\(totalEtapCount), Kartlar devam et"
        case .flashcardSummary:
            return "Etap \(nextEtapNumber)/\(totalEtapCount), Bilmediklerim Sepeti devam et"
        case .match, .quiz, .oddOneOut:
            if stageSubPhaseCount > 1 {
                return "Etap \(nextEtapNumber)/\(totalEtapCount), \(resumeStage.title), Faz \(nextSubPhaseNumber)/\(stageSubPhaseCount) devam et"
            }
            return "Etap \(nextEtapNumber)/\(totalEtapCount), \(resumeStage.title) devam et"
        }
    }
}
