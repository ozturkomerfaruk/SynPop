import Foundation
import Observation

@Observable
@MainActor
final class LevelSessionModel {
    private struct PendingPairSeed: Equatable {
        let pairKey: String
        let group: SynonymGroup
        let firstTerm: SynonymTerm
        let secondTerm: SynonymTerm
        let preferredPromptID: String?
    }

    let level: GameLevel
    private let library: WordLibrary
    private let onSaveCheckpoint: (LevelCheckpoint) -> Void
    private let onClearCheckpoint: () -> Void
    private let onAdvanceTheme: () -> Void

    private let targetVisiblePairs = 7
    private let minimumMatchGroupCount = 3
    private let quizReviewMasteryHits = 1
    private let oddOneOutReviewMasteryHits = 1
    private let groupFindReviewMasteryHits = 1

    private(set) var sessionID = UUID()
    private(set) var etaps: [LevelEtap] = []
    private(set) var currentEtapIndex = 0
    private(set) var highestReachedEtapIndex = 0
    private(set) var currentPhase: EtapPhase = .match

    // Flashcard screening state (normal levels only; Daily skips directly to Match)
    private(set) var flashcardRemainingCards: [FlashcardCard] = []
    private(set) var flashcardInitialCardCount = 0
    private(set) var flashcardUnknownGroupIDs: [String] = []
    private(set) var isCurrentFlashcardFlipped = false
    private var flashcardUndoStack: [FlashcardHistorySnapshot] = []
    private(set) var levelKnownGroupCount = 0
    private(set) var levelPracticedGroupCount = 0

    // Streaming Match state (multi-phase per game)
    private var currentEtapMatchPhases: [MatchStageData] = []
    private(set) var currentMatchPhaseIndex = 0
    private(set) var activeMatchTiles: [MatchTile] = []
    private(set) var matchedPairsInEtap = 0
    private(set) var totalPairsInEtap = 0
    private(set) var selectedTile: MatchTile?
    private(set) var wrongTileIDs: Set<UUID> = []
    private(set) var matchLayoutRevision = 0

    private var matchReviewStageData: MatchStageData?
    private var remainingMatchPairs: [MatchPair] = []
    private var matchMistakePairs: [String: PendingPairSeed] = [:]
    private var mistakeTileIDsInCurrentRound: Set<UUID> = []

    // Quiz state (multi-phase per game)
    private var currentEtapQuizPhases: [[QuizQuestion]] = []
    private(set) var currentQuizPhaseIndex = 0
    private(set) var currentEtapQuizQuestions: [QuizQuestion] = []
    private(set) var currentQuestionIndex = 0
    private(set) var selectedWrongOptionIDs: Set<String> = []
    private(set) var selectedCorrectOptionID: String?
    private var hasPendingQuizAdvance = false

    @ObservationIgnored
    private lazy var levelTermPool: [(groupID: String, term: SynonymTerm)] = level.groups.flatMap { group in
        group.terms.map { (group.id, $0) }
    }
    @ObservationIgnored
    private lazy var globalTermPool: [(groupID: String, term: SynonymTerm)] = library.groups.flatMap { group in
        group.terms.map { (group.id, $0) }
    }

    // Stage-local Quiz mistake review state
    private var quizMistakePairs: [String: PendingPairSeed] = [:]
    private(set) var mistakeReviewItems: [MistakeReviewItem] = []
    private(set) var currentReviewQuestion: QuizQuestion?
    private(set) var currentReviewItemID: String?
    private var lastReviewedItemID: String?
    private var lastReviewedGroupID: String?

    // Odd-One-Out & Stage-local mistake review state (multi-phase per game)
    private var currentEtapOddOneOutPhases: [[OddOneOutQuestion]] = []
    private(set) var currentOddOneOutPhaseIndex = 0
    private(set) var currentEtapOddOneOutQuestions: [OddOneOutQuestion] = []
    private(set) var currentOddOneOutIndex = 0
    private(set) var oddOneOutWrongCardIDs: Set<String> = []
    private(set) var oddOneOutResolvedOddID: String?
    private var oddOneOutMistakePairs: [String: PendingPairSeed] = [:]
    private(set) var oddOneOutReviewItems: [MistakeReviewItem] = []
    private(set) var currentOddOneOutReviewQuestion: OddOneOutQuestion?
    private(set) var currentOddOneOutReviewItemID: String?
    private var lastOddOneOutReviewedItemID: String?
    private var lastOddOneOutReviewedGroupID: String?
    private var lastOddOneOutReviewIntruderWord: String?
    private var oddOneOutLastIntruderByItemID: [String: String] = [:]

    // Group-Find ("Grubu Bul") & Stage-local mistake review state (multi-phase per game)
    private var currentEtapGroupFindPhases: [[GroupFindQuestion]] = []
    private(set) var currentGroupFindPhaseIndex = 0
    private(set) var currentEtapGroupFindQuestions: [GroupFindQuestion] = []
    private(set) var currentGroupFindIndex = 0
    private(set) var groupFindSelectedOptionIDs: Set<String> = []
    private(set) var groupFindConfirmedCorrectIDs: Set<String> = []
    private(set) var groupFindConfirmedWrongIDs: Set<String> = []
    private(set) var groupFindFeedback: GroupFindFeedback?
    private(set) var groupFindIsResolved = false
    private var groupFindHadWrongAttemptInCurrentQuestion = false
    private var groupFindMistakeGroups: [String: SynonymGroup] = [:]
    private(set) var groupFindReviewItems: [GroupFindReviewItem] = []
    private(set) var currentGroupFindReviewQuestion: GroupFindQuestion?
    private(set) var currentGroupFindReviewItemID: String?
    private var lastGroupFindReviewedGroupID: String?
    private var groupFindLastDistractorsByGroupID: [String: Set<String>] = [:]

    // Progress & Visual Feedback
    private(set) var completedSteps = 0
    private(set) var totalSteps = 1
    private(set) var streak = 0
    private(set) var maxStreak = 0
    private(set) var mistakes = 0
    private(set) var isLevelComplete = false

    private(set) var popBurstTrigger = 0

    private var transitionTask: Task<Void, Never>?
    private var wrongResetTask: Task<Void, Never>?

    init(
        level: GameLevel,
        library: WordLibrary,
        checkpoint: LevelCheckpoint? = nil,
        onSaveCheckpoint: @escaping (LevelCheckpoint) -> Void = { _ in },
        onClearCheckpoint: @escaping () -> Void = {},
        onAdvanceTheme: @escaping () -> Void = {}
    ) {
        self.level = level
        self.library = library
        self.onSaveCheckpoint = onSaveCheckpoint
        self.onClearCheckpoint = onClearCheckpoint
        self.onAdvanceTheme = onAdvanceTheme

        if let checkpoint, startFromCheckpoint(checkpoint) {
            return
        }

        restart()
    }

    var usesFlashcardScreening: Bool {
        !level.isDaily
    }

    var currentEtap: LevelEtap? {
        guard !isLevelComplete, etaps.indices.contains(currentEtapIndex) else { return nil }
        return etaps[currentEtapIndex]
    }

    var currentMode: GameMode {
        currentPhase.mode
    }

    var currentFlashcard: FlashcardCard? {
        guard !isLevelComplete, currentPhase == .flashcard else { return nil }
        return flashcardRemainingCards.first
    }

    var visibleFlashcards: [FlashcardCard] {
        guard !isLevelComplete, currentPhase == .flashcard else { return [] }
        return Array(flashcardRemainingCards.prefix(4))
    }

    var nextFlashcard: FlashcardCard? {
        guard !isLevelComplete, currentPhase == .flashcard, flashcardRemainingCards.count > 1 else {
            return nil
        }
        return flashcardRemainingCards[1]
    }

    var thirdFlashcard: FlashcardCard? {
        guard !isLevelComplete, currentPhase == .flashcard, flashcardRemainingCards.count > 2 else {
            return nil
        }
        return flashcardRemainingCards[2]
    }

    var canUndoFlashcard: Bool {
        !isLevelComplete && currentPhase == .flashcard && !flashcardUndoStack.isEmpty
    }

    var flashcardUnknownGroups: [SynonymGroup] {
        guard let etap = currentEtap else { return [] }
        let unknownSet = Set(flashcardUnknownGroupIDs)
        return etap.allGroups.filter { unknownSet.contains($0.id) }
    }

    var flashcardKnownGroups: [SynonymGroup] {
        guard let etap = currentEtap else { return [] }
        let unknownSet = Set(flashcardUnknownGroupIDs)
        return etap.allGroups.filter { !unknownSet.contains($0.id) }
    }

    var flashcardConfirmedKnownGroupCount: Int {
        guard let etap = currentEtap else { return 0 }
        let unknownSet = Set(flashcardUnknownGroupIDs)
        let pendingGroupIDs = Set(flashcardRemainingCards.map(\.group.id))
        return etap.allGroups.count { group in
            !unknownSet.contains(group.id) && !pendingGroupIDs.contains(group.id)
        }
    }

    var flashcardUnknownGroupCount: Int {
        flashcardUnknownGroupIDs.count
    }

    var flashcardRemainingCardCount: Int {
        flashcardRemainingCards.count
    }

    var flashcardWillSkipMatch: Bool {
        flashcardUnknownGroupIDs.count < minimumMatchGroupCount
    }

    var hasNextEtap: Bool {
        currentEtapIndex + 1 < etaps.count
    }

    var nextEtapNumber: Int? {
        hasNextEtap ? currentEtapIndex + 2 : nil
    }

    var totalLevelGroupCount: Int {
        etaps.reduce(0) { $0 + $1.allGroups.count }
    }

    var isMatchMistakeReview: Bool {
        currentPhase == .matchMistakeReview
    }

    var currentMatchData: MatchStageData? {
        switch currentPhase {
        case .match:
            guard currentEtapMatchPhases.indices.contains(currentMatchPhaseIndex) else {
                return nil
            }
            return currentEtapMatchPhases[currentMatchPhaseIndex]
        case .matchMistakeReview:
            return matchReviewStageData
        case .flashcard, .flashcardSummary, .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview, .groupFind, .groupFindMistakeReview:
            return nil
        }
    }

    var activeGamePhaseProgress: (currentIndex: Int, totalCount: Int)? {
        guard !isLevelComplete else { return nil }
        switch currentPhase {
        case .flashcard, .flashcardSummary:
            return nil
        case .match, .matchMistakeReview:
            guard !currentEtapMatchPhases.isEmpty else { return nil }
            return (currentMatchPhaseIndex, currentEtapMatchPhases.count)
        case .quiz, .quizMistakeReview:
            guard !currentEtapQuizPhases.isEmpty else { return nil }
            return (currentQuizPhaseIndex, currentEtapQuizPhases.count)
        case .oddOneOut, .oddOneOutMistakeReview:
            guard !currentEtapOddOneOutPhases.isEmpty else { return nil }
            return (currentOddOneOutPhaseIndex, currentEtapOddOneOutPhases.count)
        case .groupFind, .groupFindMistakeReview:
            guard !currentEtapGroupFindPhases.isEmpty else { return nil }
            return (currentGroupFindPhaseIndex, currentEtapGroupFindPhases.count)
        }
    }

    var activeQuizQuestion: QuizQuestion? {
        switch currentPhase {
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .oddOneOut, .oddOneOutMistakeReview, .groupFind, .groupFindMistakeReview:
            return nil
        case .quiz:
            guard !isLevelComplete,
                  currentEtapQuizQuestions.indices.contains(currentQuestionIndex) else {
                return nil
            }
            return currentEtapQuizQuestions[currentQuestionIndex]
        case .quizMistakeReview:
            return currentReviewQuestion
        }
    }

    var quizProgress: (current: Int, total: Int)? {
        guard currentPhase == .quiz,
              !isLevelComplete,
              !currentEtapQuizQuestions.isEmpty else {
            return nil
        }
        return (
            current: min(currentQuestionIndex + 1, currentEtapQuizQuestions.count),
            total: currentEtapQuizQuestions.count
        )
    }

    var activeOddOneOutQuestion: OddOneOutQuestion? {
        switch currentPhase {
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .quiz, .quizMistakeReview, .groupFind, .groupFindMistakeReview:
            return nil
        case .oddOneOut:
            guard !isLevelComplete,
                  currentEtapOddOneOutQuestions.indices.contains(currentOddOneOutIndex) else {
                return nil
            }
            return currentEtapOddOneOutQuestions[currentOddOneOutIndex]
        case .oddOneOutMistakeReview:
            return currentOddOneOutReviewQuestion
        }
    }

    var oddOneOutProgress: (current: Int, total: Int)? {
        guard currentPhase == .oddOneOut,
              !isLevelComplete,
              !currentEtapOddOneOutQuestions.isEmpty else {
            return nil
        }
        return (
            current: min(currentOddOneOutIndex + 1, currentEtapOddOneOutQuestions.count),
            total: currentEtapOddOneOutQuestions.count
        )
    }

    var activeGroupFindQuestion: GroupFindQuestion? {
        switch currentPhase {
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview:
            return nil
        case .groupFind:
            guard !isLevelComplete,
                  currentEtapGroupFindQuestions.indices.contains(currentGroupFindIndex) else {
                return nil
            }
            return currentEtapGroupFindQuestions[currentGroupFindIndex]
        case .groupFindMistakeReview:
            return currentGroupFindReviewQuestion
        }
    }

    var groupFindProgress: (current: Int, total: Int)? {
        guard currentPhase == .groupFind,
              !isLevelComplete,
              !currentEtapGroupFindQuestions.isEmpty else {
            return nil
        }
        return (
            current: min(currentGroupFindIndex + 1, currentEtapGroupFindQuestions.count),
            total: currentEtapGroupFindQuestions.count
        )
    }

    var canSubmitGroupFind: Bool {
        currentPhase.isGroupFindStage
            && activeGroupFindQuestion != nil
            && !groupFindIsResolved
            && groupFindFeedback == nil
            && !groupFindSelectedOptionIDs.isEmpty
            && (groupFindConfirmedCorrectIDs.count + groupFindSelectedOptionIDs.count) >= 2
    }

    var assistantContextKey: AssistantContextKey {
        if isLevelComplete {
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                gameSubPhaseIndex: 0,
                isLevelComplete: true,
                stageID: nil,
                visibleTileIDs: []
            )
        }

        switch currentPhase {
        case .flashcard:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                gameSubPhaseIndex: 0,
                isLevelComplete: false,
                stageID: currentFlashcard?.id,
                visibleTileIDs: []
            )
        case .flashcardSummary:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                gameSubPhaseIndex: 0,
                isLevelComplete: false,
                stageID: currentEtap?.id,
                visibleTileIDs: []
            )
        case .match, .matchMistakeReview:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                gameSubPhaseIndex: currentMatchPhaseIndex,
                isLevelComplete: false,
                stageID: currentMatchData?.id,
                visibleTileIDs: activeMatchTiles.map(\.id)
            )
        case .quiz, .quizMistakeReview:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                gameSubPhaseIndex: currentQuizPhaseIndex,
                isLevelComplete: false,
                stageID: activeQuizQuestion?.id,
                visibleTileIDs: []
            )
        case .oddOneOut, .oddOneOutMistakeReview:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                gameSubPhaseIndex: currentOddOneOutPhaseIndex,
                isLevelComplete: false,
                stageID: activeOddOneOutQuestion?.id,
                visibleTileIDs: []
            )
        case .groupFind, .groupFindMistakeReview:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                gameSubPhaseIndex: currentGroupFindPhaseIndex,
                isLevelComplete: false,
                stageID: activeGroupFindQuestion?.id,
                visibleTileIDs: []
            )
        }
    }

    var currentReviewItem: MistakeReviewItem? {
        switch currentPhase {
        case .quizMistakeReview:
            guard let id = currentReviewItemID else { return nil }
            return mistakeReviewItems.first { $0.id == id }
        case .oddOneOutMistakeReview:
            guard let id = currentOddOneOutReviewItemID else { return nil }
            return oddOneOutReviewItems.first { $0.id == id }
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .quiz, .oddOneOut, .groupFind, .groupFindMistakeReview:
            return nil
        }
    }

    var currentGroupFindReviewItem: GroupFindReviewItem? {
        guard currentPhase == .groupFindMistakeReview,
              let id = currentGroupFindReviewItemID else {
            return nil
        }
        return groupFindReviewItems.first { $0.id == id }
    }

    var remainingReviewWordCount: Int {
        switch currentPhase {
        case .oddOneOutMistakeReview:
            oddOneOutReviewItems.count { !$0.isMastered }
        case .groupFindMistakeReview:
            groupFindReviewItems.count { !$0.isMastered }
        default:
            mistakeReviewItems.count { !$0.isMastered }
        }
    }

    var etapLabel: String {
        guard !etaps.isEmpty else { return "" }
        let current = min(currentEtapIndex + 1, etaps.count)
        return "Etap \(current)/\(etaps.count)"
    }

    var completedEtapCount: Int {
        guard !etaps.isEmpty else { return 0 }
        if isLevelComplete { return etaps.count }
        return min(max(currentEtapIndex, 0), etaps.count)
    }

    var totalPhaseCount: Int {
        etaps.reduce(0) { $0 + $1.totalPhaseCount }
    }

    var completedPhaseCount: Int {
        let total = totalPhaseCount
        guard total > 0 else { return 0 }
        if isLevelComplete { return total }
        guard etaps.indices.contains(currentEtapIndex) else { return 0 }

        let priorEtapPhases = etaps[..<currentEtapIndex].reduce(0) { $0 + $1.totalPhaseCount }
        let activeEtap = etaps[currentEtapIndex]
        let completedInCurrentEtap = completedPracticePhases(in: activeEtap)

        return min(total, priorEtapPhases + completedInCurrentEtap)
    }

    private func completedPracticePhases(in activeEtap: LevelEtap) -> Int {
        switch currentPhase {
        case .flashcard, .flashcardSummary:
            return 0
        case .match, .matchMistakeReview:
            return min(max(currentMatchPhaseIndex, 0), activeEtap.matchPhaseCount)
        case .quiz, .quizMistakeReview:
            return activeEtap.matchPhaseCount
                + min(max(currentQuizPhaseIndex, 0), activeEtap.quizPhaseCount)
        case .oddOneOut, .oddOneOutMistakeReview:
            return activeEtap.matchPhaseCount
                + activeEtap.quizPhaseCount
                + min(max(currentOddOneOutPhaseIndex, 0), activeEtap.oddOneOutPhaseCount)
        case .groupFind, .groupFindMistakeReview:
            return activeEtap.matchPhaseCount
                + activeEtap.quizPhaseCount
                + activeEtap.oddOneOutPhaseCount
                + min(max(currentGroupFindPhaseIndex, 0), activeEtap.groupFindPhaseCount)
        }
    }

    var progressFraction: Double {
        if isLevelComplete { return 1.0 }

        if usesFlashcardScreening {
            guard !etaps.isEmpty, etaps.indices.contains(currentEtapIndex) else { return 0 }
            let etapCount = Double(etaps.count)
            let baseProgress = Double(currentEtapIndex) / etapCount
            let etapSlice = 1.0 / etapCount
            let flashcardWeight = 0.40

            switch currentPhase {
            case .flashcard:
                let doneCards = max(0, flashcardInitialCardCount - flashcardRemainingCards.count)
                let cardRatio = flashcardInitialCardCount > 0
                    ? Double(doneCards) / Double(flashcardInitialCardCount)
                    : 1.0
                return min(1.0, baseProgress + etapSlice * (flashcardWeight * cardRatio))
            case .flashcardSummary:
                return min(1.0, baseProgress + etapSlice * flashcardWeight)
            case .match, .matchMistakeReview, .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview, .groupFind, .groupFindMistakeReview:
                let activeEtap = etaps[currentEtapIndex]
                let practicePhases = max(1, activeEtap.totalPhaseCount)
                let donePracticePhases = completedPracticePhases(in: activeEtap)
                let gameRatio = Double(donePracticePhases) / Double(practicePhases)
                return min(1.0, baseProgress + etapSlice * (flashcardWeight + (1.0 - flashcardWeight) * gameRatio))
            }
        }

        let total = totalPhaseCount
        guard total > 0 else { return 0 }
        return Double(completedPhaseCount) / Double(total)
    }

    var accuracy: Int {
        let attempts = completedSteps + mistakes
        guard attempts > 0 else { return 100 }
        return Int((Double(completedSteps) / Double(attempts) * 100).rounded())
    }

    var earnedStars: Int {
        if accuracy >= 92 { return 3 }
        if accuracy >= 80 { return 2 }
        return 1
    }

    func restart() {
        cancelPendingTasks()
        sessionID = UUID()

        let rounds = WordLibrary.partitionIntoEtaps(level.groups)
        etaps = buildEtaps(from: rounds)
        currentEtapIndex = 0
        highestReachedEtapIndex = 0
        currentEtapMatchPhases = []
        currentMatchPhaseIndex = 0
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        matchReviewStageData = nil
        currentEtapQuizPhases = []
        currentQuizPhaseIndex = 0
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        hasPendingQuizAdvance = false
        resetOddOneOutState()
        resetGroupFindState()

        completedSteps = 0
        totalSteps = max(1, etaps.reduce(0) { $0 + $1.baseStepCount })
        streak = 0
        maxStreak = 0
        mistakes = 0
        levelKnownGroupCount = 0
        levelPracticedGroupCount = 0
        resetFlashcardState()
        isLevelComplete = false

        prepareCurrentEtap()
    }

    // MARK: - Flashcard Screening Handlers (Normal Levels)

    func flipCurrentFlashcard() {
        guard currentPhase == .flashcard, currentFlashcard != nil else { return }
        isCurrentFlashcardFlipped.toggle()
    }

    func swipeCurrentFlashcard(_ direction: FlashcardSwipeDirection) {
        guard currentPhase == .flashcard,
              let card = flashcardRemainingCards.first else {
            return
        }

        flashcardUndoStack.append(
            FlashcardHistorySnapshot(
                remainingCards: flashcardRemainingCards,
                unknownGroupIDs: flashcardUnknownGroupIDs
            )
        )
        isCurrentFlashcardFlipped = false
        flashcardRemainingCards.removeFirst()

        switch direction {
        case .known:
            // Strict per-word screening: only this single card is dismissed.
            // Sibling words from the same group stay in the deck so every word is verified.
            break
        case .unknown:
            if !flashcardUnknownGroupIDs.contains(card.group.id) {
                flashcardUnknownGroupIDs.append(card.group.id)
            }
            // The whole group is now in the basket; prune any remaining sibling cards from the queue.
            flashcardRemainingCards.removeAll { $0.group.id == card.group.id }
        }

        if flashcardRemainingCards.isEmpty {
            currentPhase = .flashcardSummary
            saveFlashcardSummaryCheckpoint()
        }
    }

    func undoLastFlashcard() {
        guard currentPhase == .flashcard,
              let snapshot = flashcardUndoStack.popLast() else {
            return
        }

        flashcardRemainingCards = snapshot.remainingCards
        flashcardUnknownGroupIDs = snapshot.unknownGroupIDs
        isCurrentFlashcardFlipped = false
    }

    /// Persists in-progress flashcard screening state on lifecycle boundaries (close,
    /// background, disappear) rather than on every swipe, avoiding synchronous JSON/UserDefaults
    /// writes and background map invalidations during 120fps card gestures.
    func persistFlashcardProgressIfNeeded() {
        guard !isLevelComplete, usesFlashcardScreening else { return }
        switch currentPhase {
        case .flashcard:
            if currentEtapIndex == 0
                && highestReachedEtapIndex == 0
                && flashcardRemainingCards.count >= flashcardInitialCardCount {
                onClearCheckpoint()
            } else {
                saveFlashcardDeckCheckpoint()
            }
        case .flashcardSummary:
            saveFlashcardSummaryCheckpoint()
        case .match, .matchMistakeReview, .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview, .groupFind, .groupFindMistakeReview:
            break
        }
    }

    func toggleBasketMembership(for groupID: String) {
        guard currentPhase == .flashcardSummary,
              let etap = currentEtap,
              etap.allGroups.contains(where: { $0.id == groupID }) else {
            return
        }

        if let existingIndex = flashcardUnknownGroupIDs.firstIndex(of: groupID) {
            flashcardUnknownGroupIDs.remove(at: existingIndex)
        } else {
            flashcardUnknownGroupIDs.append(groupID)
        }
    }

    func startPracticeFromFlashcardSummary() {
        guard currentPhase == .flashcardSummary,
              let etap = currentEtap else {
            return
        }

        let practiceGroups = flashcardUnknownGroups
        resetFlashcardState()

        guard !practiceGroups.isEmpty else {
            etaps[currentEtapIndex] = LevelEtap(
                number: etap.number,
                allGroups: etap.allGroups,
                groups: [],
                matchPhases: [],
                quizQuestionCount: 0,
                quizPhaseCount: 0,
                oddOneOutQuestionCount: 0,
                oddOneOutPhaseCount: 0,
                groupFindQuestionCount: 0,
                groupFindPhaseCount: 0
            )
            completeCurrentEtap()
            return
        }

        let updatedEtap = makePracticeEtap(
            number: etap.number,
            allGroups: etap.allGroups,
            practiceGroups: practiceGroups
        )
        etaps[currentEtapIndex] = updatedEtap
        totalSteps = max(1, completedSteps + etaps[currentEtapIndex...].reduce(0) { $0 + $1.baseStepCount })

        onAdvanceTheme()

        if !updatedEtap.matchPhases.isEmpty {
            currentEtapMatchPhases = updatedEtap.matchPhases
            savePhaseCheckpoint(
                etapIndex: currentEtapIndex,
                stage: .match,
                subPhaseIndex: 0,
                stageSubPhaseCount: updatedEtap.matchPhases.count,
                savedStagePhases: nil
            )
            startMatchSubPhase(at: 0)
        } else if updatedEtap.quizQuestionCount > 0 {
            let previousEtapIndex = currentEtapIndex
            enterQuizPhase()
            guard !isLevelComplete, currentEtapIndex == previousEtapIndex else { return }
            if currentPhase == .quiz {
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .quiz,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapQuizPhases.count,
                    savedStagePhases: nil
                )
            } else if currentPhase == .oddOneOut {
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .oddOneOut,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapOddOneOutPhases.count,
                    savedStagePhases: nil
                )
            } else if currentPhase == .groupFind {
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .groupFind,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapGroupFindPhases.count,
                    savedStagePhases: nil
                )
            }
        } else if updatedEtap.oddOneOutQuestionCount > 0 {
            let previousEtapIndex = currentEtapIndex
            enterOddOneOutPhase()
            guard !isLevelComplete, currentEtapIndex == previousEtapIndex else { return }
            if currentPhase == .oddOneOut {
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .oddOneOut,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapOddOneOutPhases.count,
                    savedStagePhases: nil
                )
            } else if currentPhase == .groupFind {
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .groupFind,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapGroupFindPhases.count,
                    savedStagePhases: nil
                )
            }
        } else if updatedEtap.groupFindQuestionCount > 0 {
            let previousEtapIndex = currentEtapIndex
            enterGroupFindPhase()
            guard !isLevelComplete, currentEtapIndex == previousEtapIndex, currentPhase == .groupFind else { return }
            savePhaseCheckpoint(
                etapIndex: currentEtapIndex,
                stage: .groupFind,
                subPhaseIndex: 0,
                stageSubPhaseCount: currentEtapGroupFindPhases.count,
                savedStagePhases: nil
            )
        } else {
            completeCurrentEtap()
        }
    }

    @discardableResult
    func tapMatchTile(_ tile: MatchTile) -> MatchTileTapOutcome {
        guard currentPhase.isMatchStage,
              currentMatchData != nil,
              activeMatchTiles.contains(where: { $0.id == tile.id }) else {
            return .ignored
        }

        guard let currentSelection = selectedTile,
              activeMatchTiles.contains(where: { $0.id == currentSelection.id }) else {
            wrongTileIDs = []
            selectedTile = tile
            return .selected(tile)
        }

        if currentSelection.id == tile.id {
            selectedTile = nil
            return .deselected(tile)
        }

        if currentSelection.groupID == tile.groupID {
            // Defensive guard: never allow identical terms to self-match.
            if currentSelection.term.id == tile.term.id {
                wrongTileIDs = []
                selectedTile = tile
                return .selected(tile)
            }

            handleCorrectMatch(firstTile: currentSelection, secondTile: tile)
            return .matched(tile)
        } else {
            selectedTile = nil
            wrongTileIDs = [currentSelection.id, tile.id]
            mistakeTileIDsInCurrentRound.insert(currentSelection.id)
            mistakeTileIDsInCurrentRound.insert(tile.id)
            recordMatchMistake(for: currentSelection)
            recordMatchMistake(for: tile)
            registerMistake()
            scheduleWrongTileReset()
            return .mismatched(tile)
        }
    }

    @discardableResult
    func selectQuizOption(_ option: SynonymTerm, deferAdvance: Bool = false) -> QuizSelectionOutcome {
        switch currentPhase {
        case .quiz:
            return handleStandardQuizSelection(option, deferAdvance: deferAdvance)
        case .quizMistakeReview:
            return handleMistakeReviewSelection(option, deferAdvance: deferAdvance)
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .oddOneOut, .oddOneOutMistakeReview, .groupFind, .groupFindMistakeReview:
            return .ignored
        }
    }

    func advancePendingQuizQuestion() {
        guard hasPendingQuizAdvance, selectedCorrectOptionID != nil else { return }
        hasPendingQuizAdvance = false
        transitionTask?.cancel()

        switch currentPhase {
        case .quiz:
            advanceStandardQuizNow()
        case .quizMistakeReview:
            advanceReviewQuizNow()
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .oddOneOut, .oddOneOutMistakeReview, .groupFind, .groupFindMistakeReview:
            break
        }
    }

    @discardableResult
    func selectOddOneOutCard(_ term: SynonymTerm) -> OddOneOutSelectionOutcome {
        switch currentPhase {
        case .oddOneOut:
            return handleStandardOddOneOutSelection(term)
        case .oddOneOutMistakeReview:
            return handleOddOneOutReviewSelection(term)
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .quiz, .quizMistakeReview, .groupFind, .groupFindMistakeReview:
            return .ignored
        }
    }

    @discardableResult
    func toggleGroupFindOption(_ term: SynonymTerm) -> GroupFindTapOutcome {
        guard currentPhase.isGroupFindStage,
              let question = activeGroupFindQuestion,
              !groupFindIsResolved,
              !groupFindConfirmedCorrectIDs.contains(term.id),
              !groupFindConfirmedWrongIDs.contains(term.id),
              question.options.contains(where: { $0.id == term.id }) else {
            return .ignored
        }

        if groupFindFeedback != nil {
            wrongResetTask?.cancel()
            groupFindFeedback = nil
        }

        if groupFindSelectedOptionIDs.contains(term.id) {
            groupFindSelectedOptionIDs.remove(term.id)
            return .deselected(term)
        } else {
            groupFindSelectedOptionIDs.insert(term.id)
            return .selected(term)
        }
    }

    @discardableResult
    func submitGroupFindSelection() -> GroupFindSubmitOutcome {
        switch currentPhase {
        case .groupFind:
            return handleStandardGroupFindSubmission()
        case .groupFindMistakeReview:
            return handleGroupFindReviewSubmission()
        case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview:
            return .ignored
        }
    }

    // MARK: - Checkpoint Restoration

    private func startFromCheckpoint(_ checkpoint: LevelCheckpoint) -> Bool {
        guard let rounds = library.resolveRounds(from: checkpoint) else {
            return false
        }

        cancelPendingTasks()
        sessionID = UUID()
        etaps = buildEtaps(from: rounds)
        guard etaps.indices.contains(checkpoint.completedEtapCount) else {
            return false
        }

        currentEtapIndex = checkpoint.completedEtapCount
        highestReachedEtapIndex = max(checkpoint.completedEtapCount, checkpoint.highestReachedEtapIndex)
        currentEtapMatchPhases = []
        currentMatchPhaseIndex = 0
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        matchReviewStageData = nil
        currentEtapQuizPhases = []
        currentQuizPhaseIndex = 0
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        hasPendingQuizAdvance = false
        resetOddOneOutState()
        resetGroupFindState()

        totalSteps = max(1, etaps.reduce(0) { $0 + $1.baseStepCount })
        if usesFlashcardScreening {
            completedSteps = max(0, checkpoint.completedSteps)
        } else {
            let priorEtapSteps = etaps[..<currentEtapIndex].reduce(0) { $0 + $1.baseStepCount }
            completedSteps = min(totalSteps, max(priorEtapSteps, checkpoint.completedSteps))
        }
        mistakes = max(0, checkpoint.mistakes)
        maxStreak = max(0, checkpoint.maxStreak)
        streak = max(0, checkpoint.streak)
        levelKnownGroupCount = checkpoint.levelKnownGroupCount
        levelPracticedGroupCount = checkpoint.levelPracticedGroupCount
        resetFlashcardState()
        isLevelComplete = false

        restoreActiveStage(from: checkpoint)
        return true
    }

    private func restoreActiveStage(from checkpoint: LevelCheckpoint) {
        guard etaps.indices.contains(currentEtapIndex) else {
            finishLevel()
            return
        }

        let baseEtap = etaps[currentEtapIndex]

        if usesFlashcardScreening {
            switch checkpoint.resumeStage {
            case .flashcard:
                if let savedCards = checkpoint.flashcardRemainingCards,
                   let restoredCards = resolveSavedFlashcards(savedCards, in: baseEtap.allGroups),
                   !restoredCards.isEmpty {
                    let validGroupIDs = Set(baseEtap.allGroups.map(\.id))
                    var seenUnknown: Set<String> = []
                    let restoredUnknownIDs = (checkpoint.flashcardUnknownGroupIDs ?? []).filter {
                        validGroupIDs.contains($0) && seenUnknown.insert($0).inserted
                    }
                    flashcardRemainingCards = restoredCards
                    flashcardInitialCardCount = max(
                        restoredCards.count,
                        checkpoint.flashcardInitialCardCount ?? restoredCards.count
                    )
                    flashcardUnknownGroupIDs = restoredUnknownIDs
                    flashcardUndoStack = []
                    isCurrentFlashcardFlipped = false
                    currentPhase = .flashcard
                } else {
                    enterFlashcardPhase(for: baseEtap)
                }
                return

            case .flashcardSummary:
                let validGroupIDs = Set(baseEtap.allGroups.map(\.id))
                var seenUnknown: Set<String> = []
                let restoredUnknownIDs = (checkpoint.flashcardUnknownGroupIDs ?? []).filter {
                    validGroupIDs.contains($0) && seenUnknown.insert($0).inserted
                }
                flashcardRemainingCards = []
                flashcardInitialCardCount = max(
                    1,
                    checkpoint.flashcardInitialCardCount ?? baseEtap.allGroups.reduce(0) { $0 + $1.terms.count }
                )
                flashcardUnknownGroupIDs = restoredUnknownIDs
                flashcardUndoStack = []
                isCurrentFlashcardFlipped = false
                currentPhase = .flashcardSummary
                return

            case .match, .quiz, .oddOneOut, .groupFind:
                if checkpoint.resumeStage == .match
                    && checkpoint.resumeSubPhaseIndex == 0
                    && checkpoint.activeEtapPracticeGroupIDs == nil {
                    // Legacy pre-flashcard etap-start checkpoint on a normal level.
                    enterFlashcardPhase(for: baseEtap)
                    return
                }

                if let practiceIDs = checkpoint.activeEtapPracticeGroupIDs {
                    let practiceIDSet = Set(practiceIDs)
                    let practiceGroups = baseEtap.allGroups.filter { practiceIDSet.contains($0.id) }
                    guard !practiceGroups.isEmpty else {
                        enterFlashcardPhase(for: baseEtap)
                        return
                    }
                    etaps[currentEtapIndex] = makePracticeEtap(
                        number: baseEtap.number,
                        allGroups: baseEtap.allGroups,
                        practiceGroups: practiceGroups
                    )
                }
            }
        }

        let etap = etaps[currentEtapIndex]

        switch checkpoint.resumeStage {
        case .flashcard, .flashcardSummary:
            prepareCurrentEtap()

        case .match:
            guard checkpoint.resumeSubPhaseIndex > 0 else {
                preparePracticeMatchStage(for: etap)
                return
            }

            if let savedPhases = checkpoint.savedStagePhases,
               let restoredBuckets = resolveSavedPhaseBuckets(savedPhases, in: etap.groups),
               restoredBuckets.indices.contains(checkpoint.resumeSubPhaseIndex) {
                let restoredMatchPhases = restoredBuckets.map { entries in
                    MatchStageData(
                        pairs: entries.map { entry in
                            makeMatchPair(
                                group: entry.group,
                                firstTerm: entry.firstTerm,
                                secondTerm: entry.secondTerm
                            )
                        }
                    )
                }
                etaps[currentEtapIndex] = LevelEtap(
                    number: etap.number,
                    allGroups: etap.allGroups,
                    groups: etap.groups,
                    matchPhases: restoredMatchPhases,
                    quizQuestionCount: etap.quizQuestionCount,
                    quizPhaseCount: etap.quizPhaseCount,
                    oddOneOutQuestionCount: etap.oddOneOutQuestionCount,
                    oddOneOutPhaseCount: etap.oddOneOutPhaseCount,
                    groupFindQuestionCount: etap.groupFindQuestionCount,
                    groupFindPhaseCount: etap.groupFindPhaseCount
                )
                currentEtapMatchPhases = restoredMatchPhases
                startMatchSubPhase(at: checkpoint.resumeSubPhaseIndex)
                return
            }

            preparePracticeMatchStage(for: etap)
            if currentEtapMatchPhases.indices.contains(checkpoint.resumeSubPhaseIndex) {
                startMatchSubPhase(at: checkpoint.resumeSubPhaseIndex)
            }

        case .quiz:
            guard checkpoint.resumeSubPhaseIndex > 0 else {
                enterQuizPhase()
                return
            }

            if let savedPhases = checkpoint.savedStagePhases,
               let restoredBuckets = resolveSavedPhaseBuckets(savedPhases, in: etap.groups),
               restoredBuckets.indices.contains(checkpoint.resumeSubPhaseIndex) {
                let restoredQuizPhases = restoredBuckets.map { entries in
                    let questions = entries.map { entry in
                        makeQuizQuestion(
                            group: entry.group,
                            prompt: entry.firstTerm,
                            answer: entry.secondTerm
                        )
                    }
                    return orderQuizQuestions(questions)
                }
                etaps[currentEtapIndex] = LevelEtap(
                    number: etap.number,
                    allGroups: etap.allGroups,
                    groups: etap.groups,
                    matchPhases: etap.matchPhases,
                    quizQuestionCount: etap.quizQuestionCount,
                    quizPhaseCount: restoredQuizPhases.count,
                    oddOneOutQuestionCount: etap.oddOneOutQuestionCount,
                    oddOneOutPhaseCount: etap.oddOneOutPhaseCount,
                    groupFindQuestionCount: etap.groupFindQuestionCount,
                    groupFindPhaseCount: etap.groupFindPhaseCount
                )
                currentEtapQuizPhases = restoredQuizPhases
                startQuizSubPhase(at: checkpoint.resumeSubPhaseIndex)
                return
            }

            enterQuizPhase()
            if currentEtapQuizPhases.indices.contains(checkpoint.resumeSubPhaseIndex) {
                startQuizSubPhase(at: checkpoint.resumeSubPhaseIndex)
            }

        case .oddOneOut:
            guard checkpoint.resumeSubPhaseIndex > 0 else {
                enterOddOneOutPhase()
                return
            }

            if let savedPhases = checkpoint.savedStagePhases,
               let restoredBuckets = resolveSavedPhaseBuckets(savedPhases, in: etap.groups),
               restoredBuckets.indices.contains(checkpoint.resumeSubPhaseIndex) {
                let etapPool = makeTermPool(from: etap.allGroups)
                var intruderUsageCounts: [String: Int] = [:]
                let restoredOddPhases = restoredBuckets.map { entries -> [OddOneOutQuestion] in
                    var questions: [OddOneOutQuestion] = []
                    questions.reserveCapacity(entries.count)
                    for entry in entries {
                        if let question = makeOddOneOutQuestion(
                            group: entry.group,
                            first: entry.firstTerm,
                            second: entry.secondTerm,
                            etapPool: etapPool,
                            intruderUsageCounts: &intruderUsageCounts
                        ) {
                            questions.append(question)
                        }
                    }
                    return orderOddOneOutQuestions(questions)
                }
                if restoredOddPhases.indices.contains(checkpoint.resumeSubPhaseIndex),
                   !restoredOddPhases[checkpoint.resumeSubPhaseIndex].isEmpty {
                    etaps[currentEtapIndex] = LevelEtap(
                        number: etap.number,
                        allGroups: etap.allGroups,
                        groups: etap.groups,
                        matchPhases: etap.matchPhases,
                        quizQuestionCount: etap.quizQuestionCount,
                        quizPhaseCount: etap.quizPhaseCount,
                        oddOneOutQuestionCount: etap.oddOneOutQuestionCount,
                        oddOneOutPhaseCount: restoredOddPhases.count,
                        groupFindQuestionCount: etap.groupFindQuestionCount,
                        groupFindPhaseCount: etap.groupFindPhaseCount
                    )
                    currentEtapOddOneOutPhases = restoredOddPhases
                    startOddOneOutSubPhase(at: checkpoint.resumeSubPhaseIndex)
                    return
                }
            }

            enterOddOneOutPhase()
            if currentEtapOddOneOutPhases.indices.contains(checkpoint.resumeSubPhaseIndex) {
                startOddOneOutSubPhase(at: checkpoint.resumeSubPhaseIndex)
            }

        case .groupFind:
            guard checkpoint.resumeSubPhaseIndex > 0 else {
                enterGroupFindPhase()
                return
            }

            if let savedGroupPhases = checkpoint.savedGroupFindPhases,
               let restoredBuckets = resolveSavedGroupFindBuckets(savedGroupPhases, in: etap.groups),
               restoredBuckets.indices.contains(checkpoint.resumeSubPhaseIndex) {
                var distractorUsageCounts: [String: Int] = [:]
                let restoredGroupFindPhases = restoredBuckets.map { bucketGroups -> [GroupFindQuestion] in
                    let phaseTargetOptionCount = groupFindTargetOptionCount(for: bucketGroups)
                    var questions: [GroupFindQuestion] = []
                    questions.reserveCapacity(bucketGroups.count)
                    for group in bucketGroups {
                        if let question = makeGroupFindQuestion(
                            for: group,
                            etapGroups: etap.allGroups,
                            targetOptionCount: phaseTargetOptionCount,
                            distractorUsageCounts: &distractorUsageCounts
                        ) {
                            questions.append(question)
                        }
                    }
                    return orderGroupFindQuestions(questions)
                }
                if restoredGroupFindPhases.indices.contains(checkpoint.resumeSubPhaseIndex),
                   !restoredGroupFindPhases[checkpoint.resumeSubPhaseIndex].isEmpty {
                    etaps[currentEtapIndex] = LevelEtap(
                        number: etap.number,
                        allGroups: etap.allGroups,
                        groups: etap.groups,
                        matchPhases: etap.matchPhases,
                        quizQuestionCount: etap.quizQuestionCount,
                        quizPhaseCount: etap.quizPhaseCount,
                        oddOneOutQuestionCount: etap.oddOneOutQuestionCount,
                        oddOneOutPhaseCount: etap.oddOneOutPhaseCount,
                        groupFindQuestionCount: etap.groupFindQuestionCount,
                        groupFindPhaseCount: restoredGroupFindPhases.count
                    )
                    currentEtapGroupFindPhases = restoredGroupFindPhases
                    startGroupFindSubPhase(at: checkpoint.resumeSubPhaseIndex)
                    return
                }
            }

            enterGroupFindPhase()
            if currentEtapGroupFindPhases.indices.contains(checkpoint.resumeSubPhaseIndex) {
                startGroupFindSubPhase(at: checkpoint.resumeSubPhaseIndex)
            }
        }
    }

    private func resolveSavedFlashcards(
        _ savedCards: [LevelCheckpoint.SavedFlashcard],
        in groups: [SynonymGroup]
    ) -> [FlashcardCard]? {
        guard !savedCards.isEmpty else { return nil }
        let groupsByID = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        var cards: [FlashcardCard] = []
        cards.reserveCapacity(savedCards.count)

        for saved in savedCards {
            guard let group = groupsByID[saved.groupID],
                  let frontTerm = group.terms.first(where: { $0.raw == saved.frontRaw })
                    ?? group.terms.first(where: { $0.normalizedFull == saved.frontRaw.lowercased() }),
                  group.terms.count >= 2 else {
                return nil
            }
            cards.append(FlashcardCard(group: group, frontTerm: frontTerm))
        }

        return cards
    }

    private func serializeFlashcards(_ cards: [FlashcardCard]) -> [LevelCheckpoint.SavedFlashcard] {
        cards.map { card in
            LevelCheckpoint.SavedFlashcard(
                groupID: card.group.id,
                frontRaw: card.frontTerm.raw
            )
        }
    }

    private func saveFlashcardDeckCheckpoint() {
        let checkpoint = LevelCheckpoint(
            levelNumber: level.number,
            roundGroupIDs: etaps.map { $0.allGroups.map(\.id) },
            completedEtapCount: currentEtapIndex,
            highestReachedEtapIndex: max(highestReachedEtapIndex, currentEtapIndex),
            completedSteps: completedSteps,
            mistakes: mistakes,
            maxStreak: maxStreak,
            streak: streak,
            resumeStage: .flashcard,
            resumeSubPhaseIndex: 0,
            stageSubPhaseCount: 1,
            savedStagePhases: nil,
            flashcardRemainingCards: serializeFlashcards(flashcardRemainingCards),
            flashcardInitialCardCount: flashcardInitialCardCount,
            flashcardUnknownGroupIDs: flashcardUnknownGroupIDs,
            activeEtapPracticeGroupIDs: nil,
            levelKnownGroupCount: levelKnownGroupCount,
            levelPracticedGroupCount: levelPracticedGroupCount
        )
        onSaveCheckpoint(checkpoint)
    }

    private func saveFlashcardSummaryCheckpoint() {
        let checkpoint = LevelCheckpoint(
            levelNumber: level.number,
            roundGroupIDs: etaps.map { $0.allGroups.map(\.id) },
            completedEtapCount: currentEtapIndex,
            highestReachedEtapIndex: max(highestReachedEtapIndex, currentEtapIndex),
            completedSteps: completedSteps,
            mistakes: mistakes,
            maxStreak: maxStreak,
            streak: streak,
            resumeStage: .flashcardSummary,
            resumeSubPhaseIndex: 0,
            stageSubPhaseCount: 1,
            savedStagePhases: nil,
            flashcardRemainingCards: nil,
            flashcardInitialCardCount: flashcardInitialCardCount,
            flashcardUnknownGroupIDs: flashcardUnknownGroupIDs,
            activeEtapPracticeGroupIDs: nil,
            levelKnownGroupCount: levelKnownGroupCount,
            levelPracticedGroupCount: levelPracticedGroupCount
        )
        onSaveCheckpoint(checkpoint)
    }

    private func resolveSavedPhaseBuckets(
        _ savedPhases: [[LevelCheckpoint.SavedPair]],
        in groups: [SynonymGroup]
    ) -> [[EtapPairEntry]]? {
        guard !savedPhases.isEmpty else { return nil }
        let groupsByID = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        var buckets: [[EtapPairEntry]] = []
        buckets.reserveCapacity(savedPhases.count)

        for savedBucket in savedPhases {
            guard !savedBucket.isEmpty else { return nil }
            var entries: [EtapPairEntry] = []
            entries.reserveCapacity(savedBucket.count)

            for savedPair in savedBucket {
                guard let group = groupsByID[savedPair.groupID],
                      let firstTerm = group.terms.first(where: { $0.raw == savedPair.firstRaw })
                        ?? group.terms.first(where: { $0.normalizedFull == savedPair.firstRaw.lowercased() }),
                      let secondTerm = group.terms.first(where: { $0.raw == savedPair.secondRaw })
                        ?? group.terms.first(where: { $0.normalizedFull == savedPair.secondRaw.lowercased() }),
                      firstTerm.id != secondTerm.id else {
                    return nil
                }
                entries.append(
                    EtapPairEntry(
                        group: group,
                        firstTerm: firstTerm,
                        secondTerm: secondTerm
                    )
                )
            }

            buckets.append(entries)
        }

        return buckets
    }

    private func resolveSavedGroupFindBuckets(
        _ savedPhases: [[String]],
        in groups: [SynonymGroup]
    ) -> [[SynonymGroup]]? {
        guard !savedPhases.isEmpty else { return nil }
        let groupsByID = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        var buckets: [[SynonymGroup]] = []
        buckets.reserveCapacity(savedPhases.count)

        for savedBucket in savedPhases {
            guard !savedBucket.isEmpty else { return nil }
            var resolved: [SynonymGroup] = []
            resolved.reserveCapacity(savedBucket.count)
            for groupID in savedBucket {
                guard let group = groupsByID[groupID], group.terms.count >= 2 else {
                    return nil
                }
                resolved.append(group)
            }
            buckets.append(resolved)
        }

        return buckets
    }

    private func savePhaseCheckpoint(
        etapIndex: Int,
        stage: LevelCheckpoint.Stage,
        subPhaseIndex: Int,
        stageSubPhaseCount: Int,
        savedStagePhases: [[LevelCheckpoint.SavedPair]]?,
        savedGroupFindPhases: [[String]]? = nil
    ) {
        let activePracticeIDs: [String]?
        if usesFlashcardScreening,
           stage != .flashcard,
           stage != .flashcardSummary,
           etaps.indices.contains(etapIndex) {
            activePracticeIDs = etaps[etapIndex].groups.map(\.id)
        } else {
            activePracticeIDs = nil
        }

        let checkpoint = LevelCheckpoint(
            levelNumber: level.number,
            roundGroupIDs: etaps.map { $0.allGroups.map(\.id) },
            completedEtapCount: etapIndex,
            highestReachedEtapIndex: max(highestReachedEtapIndex, etapIndex),
            completedSteps: completedSteps,
            mistakes: mistakes,
            maxStreak: maxStreak,
            streak: streak,
            resumeStage: stage,
            resumeSubPhaseIndex: subPhaseIndex,
            stageSubPhaseCount: max(1, stageSubPhaseCount),
            savedStagePhases: savedStagePhases,
            savedGroupFindPhases: savedGroupFindPhases,
            flashcardRemainingCards: nil,
            flashcardInitialCardCount: nil,
            flashcardUnknownGroupIDs: nil,
            activeEtapPracticeGroupIDs: activePracticeIDs,
            levelKnownGroupCount: levelKnownGroupCount,
            levelPracticedGroupCount: levelPracticedGroupCount
        )
        onSaveCheckpoint(checkpoint)
    }

    private func serializeMatchPhases(_ phases: [MatchStageData]) -> [[LevelCheckpoint.SavedPair]] {
        phases.map { stage in
            stage.pairs.map { pair in
                LevelCheckpoint.SavedPair(
                    groupID: pair.group.id,
                    firstRaw: pair.first.term.raw,
                    secondRaw: pair.second.term.raw
                )
            }
        }
    }

    private func serializeQuizPhases(_ phases: [[QuizQuestion]]) -> [[LevelCheckpoint.SavedPair]] {
        phases.map { questions in
            questions.map { question in
                LevelCheckpoint.SavedPair(
                    groupID: question.groupID,
                    firstRaw: question.prompt.raw,
                    secondRaw: question.correctAnswer.raw
                )
            }
        }
    }

    private func serializeOddOneOutPhases(_ phases: [[OddOneOutQuestion]]) -> [[LevelCheckpoint.SavedPair]] {
        phases.map { questions in
            questions.map { question in
                LevelCheckpoint.SavedPair(
                    groupID: question.groupID,
                    firstRaw: question.synonymFirst.raw,
                    secondRaw: question.synonymSecond.raw
                )
            }
        }
    }

    private func serializeGroupFindPhases(_ phases: [[GroupFindQuestion]]) -> [[String]] {
        phases.map { questions in
            questions.map(\.groupID)
        }
    }

    // MARK: - Match Handlers

    private func handleCorrectMatch(firstTile: MatchTile, secondTile: MatchTile) {
        let removedIDs: Set<UUID> = [firstTile.id, secondTile.id]
        activeMatchTiles.removeAll { removedIDs.contains($0.id) }
        selectedTile = nil
        wrongTileIDs = []

        switch currentPhase {
        case .match:
            matchedPairsInEtap += 1
            registerSuccess(incrementCompletedSteps: true)
        case .matchMistakeReview:
            matchedPairsInEtap += 1
            let isCleanMatch = !mistakeTileIDsInCurrentRound.contains(firstTile.id)
                && !mistakeTileIDsInCurrentRound.contains(secondTile.id)
            registerSuccess(incrementCompletedSteps: false, incrementStreak: isCleanMatch)
        case .flashcard, .flashcardSummary, .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview, .groupFind, .groupFindMistakeReview:
            return
        }

        refillActivePairs(shuffleAll: false)
        matchLayoutRevision += 1

        if activeMatchTiles.isEmpty && remainingMatchPairs.isEmpty {
            if !matchMistakePairs.isEmpty {
                schedulePhaseAdvanceToMatchMistakeReview()
            } else {
                scheduleAdvanceAfterMatchSubPhase()
            }
        }
    }

    // MARK: - Quiz & Mistake Review Handlers

    private func handleStandardQuizSelection(
        _ option: SynonymTerm,
        deferAdvance: Bool
    ) -> QuizSelectionOutcome {
        guard let question = activeQuizQuestion,
              selectedCorrectOptionID == nil,
              !selectedWrongOptionIDs.contains(option.id) else {
            return .ignored
        }

        if option.id == question.correctAnswer.id {
            selectedCorrectOptionID = option.id
            let cleanHit = selectedWrongOptionIDs.isEmpty
            let delayMilliseconds = cleanHit ? 240 : 300
            registerSuccess(incrementCompletedSteps: true, incrementStreak: cleanHit)
            if deferAdvance {
                hasPendingQuizAdvance = true
            } else {
                hasPendingQuizAdvance = false
                scheduleQuizAdvance(delayMilliseconds: delayMilliseconds)
            }
            return .correct(option, minimumDelayMilliseconds: delayMilliseconds)
        } else {
            selectedWrongOptionIDs.insert(option.id)
            recordQuizMistake(for: question)
            registerMistake()
            return .wrong(option)
        }
    }

    private func handleMistakeReviewSelection(
        _ option: SynonymTerm,
        deferAdvance: Bool
    ) -> QuizSelectionOutcome {
        guard let question = currentReviewQuestion,
              let itemID = currentReviewItemID,
              let itemIndex = mistakeReviewItems.firstIndex(where: { $0.id == itemID }),
              selectedCorrectOptionID == nil,
              !selectedWrongOptionIDs.contains(option.id) else {
            return .ignored
        }

        if option.id == question.correctAnswer.id {
            selectedCorrectOptionID = option.id
            let cleanHit = selectedWrongOptionIDs.isEmpty
            let delayMilliseconds = cleanHit ? 200 : 280

            if cleanHit {
                mistakeReviewItems[itemIndex].cleanHits += 1
                registerSuccess(incrementCompletedSteps: false, incrementStreak: true)
            }

            if deferAdvance {
                hasPendingQuizAdvance = true
            } else {
                hasPendingQuizAdvance = false
                scheduleReviewAdvance(delayMilliseconds: delayMilliseconds)
            }
            return .correct(option, minimumDelayMilliseconds: delayMilliseconds)
        } else {
            selectedWrongOptionIDs.insert(option.id)
            mistakeReviewItems[itemIndex].cleanHits = 0
            mistakeReviewItems[itemIndex].requiredCleanHits = quizReviewMasteryHits
            registerMistake()
            return .wrong(option)
        }
    }

    private func recordMatchMistake(for tile: MatchTile) {
        guard let group = library.group(withID: tile.groupID), group.terms.count >= 2 else { return }

        let partner = activeMatchTiles.first {
            $0.groupID == tile.groupID
                && $0.id != tile.id
                && $0.term.id == tile.partnerTerm?.id
                && $0.term.id != tile.term.id
        }?.term ?? activeMatchTiles.first {
            $0.groupID == tile.groupID
                && $0.id != tile.id
                && $0.term.id != tile.term.id
        }?.term ?? tile.partnerTerm.flatMap { candidate in
            candidate.id != tile.term.id ? candidate : nil
        } ?? group.terms.first {
            $0.id != tile.term.id
        }

        guard let partner else { return }
        let key = MatchPair.makePairKey(groupID: group.id, first: tile.term, second: partner)
        matchMistakePairs[key] = PendingPairSeed(
            pairKey: key,
            group: group,
            firstTerm: tile.term,
            secondTerm: partner,
            preferredPromptID: nil
        )
    }

    private func recordQuizMistake(for question: QuizQuestion) {
        guard let group = library.group(withID: question.groupID) else { return }
        let key = MatchPair.makePairKey(
            groupID: group.id,
            first: question.prompt,
            second: question.correctAnswer
        )
        if quizMistakePairs[key] == nil {
            quizMistakePairs[key] = PendingPairSeed(
                pairKey: key,
                group: group,
                firstTerm: question.prompt,
                secondTerm: question.correctAnswer,
                preferredPromptID: question.prompt.id
            )
        }
    }

    // MARK: - Odd-One-Out Handlers

    private func handleStandardOddOneOutSelection(_ term: SynonymTerm) -> OddOneOutSelectionOutcome {
        guard let question = activeOddOneOutQuestion,
              oddOneOutResolvedOddID == nil,
              !oddOneOutWrongCardIDs.contains(term.id),
              question.cards.contains(where: { $0.id == term.id }) else {
            return .ignored
        }

        if term.id == question.oddTerm.id {
            oddOneOutResolvedOddID = term.id
            let cleanHit = oddOneOutWrongCardIDs.isEmpty
            let delayMilliseconds = cleanHit ? 480 : 560
            registerSuccess(incrementCompletedSteps: true, incrementStreak: cleanHit)
            scheduleOddOneOutAdvance(delayMilliseconds: delayMilliseconds)
            return .correct(term)
        } else {
            oddOneOutWrongCardIDs.insert(term.id)
            recordOddOneOutMistake(for: question)
            registerMistake()
            return .wrong(term)
        }
    }

    private func handleOddOneOutReviewSelection(_ term: SynonymTerm) -> OddOneOutSelectionOutcome {
        guard let question = currentOddOneOutReviewQuestion,
              let itemID = currentOddOneOutReviewItemID,
              let itemIndex = oddOneOutReviewItems.firstIndex(where: { $0.id == itemID }),
              oddOneOutResolvedOddID == nil,
              !oddOneOutWrongCardIDs.contains(term.id),
              question.cards.contains(where: { $0.id == term.id }) else {
            return .ignored
        }

        if term.id == question.oddTerm.id {
            oddOneOutResolvedOddID = term.id
            let cleanHit = oddOneOutWrongCardIDs.isEmpty
            let delayMilliseconds = cleanHit ? 440 : 540

            if cleanHit {
                oddOneOutReviewItems[itemIndex].cleanHits += 1
                registerSuccess(incrementCompletedSteps: false, incrementStreak: true)
            }

            scheduleOddOneOutReviewAdvance(delayMilliseconds: delayMilliseconds)
            return .correct(term)
        } else {
            oddOneOutWrongCardIDs.insert(term.id)
            oddOneOutReviewItems[itemIndex].cleanHits = 0
            oddOneOutReviewItems[itemIndex].requiredCleanHits = oddOneOutReviewMasteryHits
            registerMistake()
            return .wrong(term)
        }
    }

    private func recordOddOneOutMistake(for question: OddOneOutQuestion) {
        guard let group = library.group(withID: question.groupID) else { return }
        let key = MatchPair.makePairKey(
            groupID: group.id,
            first: question.synonymFirst,
            second: question.synonymSecond
        )
        oddOneOutLastIntruderByItemID[key] = question.oddTerm.normalizedWord
        if oddOneOutMistakePairs[key] == nil {
            oddOneOutMistakePairs[key] = PendingPairSeed(
                pairKey: key,
                group: group,
                firstTerm: question.synonymFirst,
                secondTerm: question.synonymSecond,
                preferredPromptID: nil
            )
        }
    }

    private func resetOddOneOutState() {
        currentEtapOddOneOutPhases = []
        currentOddOneOutPhaseIndex = 0
        currentEtapOddOneOutQuestions = []
        currentOddOneOutIndex = 0
        oddOneOutWrongCardIDs = []
        oddOneOutResolvedOddID = nil
        oddOneOutMistakePairs = [:]
        oddOneOutReviewItems = []
        currentOddOneOutReviewQuestion = nil
        currentOddOneOutReviewItemID = nil
        lastOddOneOutReviewedItemID = nil
        lastOddOneOutReviewedGroupID = nil
        lastOddOneOutReviewIntruderWord = nil
        oddOneOutLastIntruderByItemID = [:]
    }

    // MARK: - Group-Find ("Grubu Bul") Handlers

    private func handleStandardGroupFindSubmission() -> GroupFindSubmitOutcome {
        guard let question = activeGroupFindQuestion,
              canSubmitGroupFind else {
            return .ignored
        }

        let newlyCorrect = groupFindSelectedOptionIDs.intersection(question.targetTermIDs)
        let newlyWrong = groupFindSelectedOptionIDs.subtracting(question.targetTermIDs)
        let updatedCorrect = groupFindConfirmedCorrectIDs.union(newlyCorrect)
        let updatedWrong = groupFindConfirmedWrongIDs.union(newlyWrong)

        groupFindSelectedOptionIDs = []
        groupFindConfirmedCorrectIDs = updatedCorrect
        groupFindConfirmedWrongIDs = updatedWrong

        if newlyWrong.isEmpty && updatedCorrect == question.targetTermIDs {
            wrongResetTask?.cancel()
            groupFindFeedback = nil
            groupFindIsResolved = true
            let cleanHit = !groupFindHadWrongAttemptInCurrentQuestion
            let delayMilliseconds = cleanHit ? 480 : 560
            registerSuccess(incrementCompletedSteps: true, incrementStreak: cleanHit)
            scheduleGroupFindAdvance(delayMilliseconds: delayMilliseconds)
            return .correct
        }

        groupFindHadWrongAttemptInCurrentQuestion = true
        recordGroupFindMistake(for: question)
        registerMistake()

        if updatedCorrect == question.targetTermIDs {
            wrongResetTask?.cancel()
            groupFindFeedback = .overSelected
            groupFindIsResolved = true
            registerSuccess(incrementCompletedSteps: true, incrementStreak: false)
            scheduleGroupFindAdvance(delayMilliseconds: 820)
        } else {
            groupFindFeedback = newlyWrong.isEmpty ? .incomplete : .wrong
            scheduleGroupFindFeedbackReset()
        }

        return .wrong
    }

    private func handleGroupFindReviewSubmission() -> GroupFindSubmitOutcome {
        guard let question = currentGroupFindReviewQuestion,
              let itemID = currentGroupFindReviewItemID,
              let itemIndex = groupFindReviewItems.firstIndex(where: { $0.id == itemID }),
              canSubmitGroupFind else {
            return .ignored
        }

        let newlyCorrect = groupFindSelectedOptionIDs.intersection(question.targetTermIDs)
        let newlyWrong = groupFindSelectedOptionIDs.subtracting(question.targetTermIDs)
        let updatedCorrect = groupFindConfirmedCorrectIDs.union(newlyCorrect)
        let updatedWrong = groupFindConfirmedWrongIDs.union(newlyWrong)

        groupFindSelectedOptionIDs = []
        groupFindConfirmedCorrectIDs = updatedCorrect
        groupFindConfirmedWrongIDs = updatedWrong

        if newlyWrong.isEmpty && updatedCorrect == question.targetTermIDs {
            wrongResetTask?.cancel()
            groupFindFeedback = nil
            groupFindIsResolved = true
            let cleanHit = !groupFindHadWrongAttemptInCurrentQuestion
            let delayMilliseconds = cleanHit ? 440 : 540

            if cleanHit {
                groupFindReviewItems[itemIndex].cleanHits += 1
                registerSuccess(incrementCompletedSteps: false, incrementStreak: true)
            }

            scheduleGroupFindReviewAdvance(delayMilliseconds: delayMilliseconds)
            return .correct
        }

        groupFindHadWrongAttemptInCurrentQuestion = true
        groupFindReviewItems[itemIndex].cleanHits = 0
        groupFindReviewItems[itemIndex].requiredCleanHits = groupFindReviewMasteryHits
        registerMistake()

        if updatedCorrect == question.targetTermIDs {
            wrongResetTask?.cancel()
            groupFindFeedback = .overSelected
            groupFindIsResolved = true
            scheduleGroupFindReviewAdvance(delayMilliseconds: 760)
        } else {
            groupFindFeedback = newlyWrong.isEmpty ? .incomplete : .wrong
            scheduleGroupFindFeedbackReset()
        }

        return .wrong
    }

    private func clearCurrentGroupFindQuestionState() {
        wrongResetTask?.cancel()
        groupFindSelectedOptionIDs = []
        groupFindConfirmedCorrectIDs = []
        groupFindConfirmedWrongIDs = []
        groupFindFeedback = nil
        groupFindIsResolved = false
        groupFindHadWrongAttemptInCurrentQuestion = false
    }

    private func recordGroupFindMistake(for question: GroupFindQuestion) {
        let distractorWords = Set(
            question.options
                .filter { !question.targetTermIDs.contains($0.id) }
                .map(\.normalizedWord)
        )
        groupFindLastDistractorsByGroupID[question.groupID] = distractorWords
        if groupFindMistakeGroups[question.groupID] == nil {
            groupFindMistakeGroups[question.groupID] = question.group
        }
    }

    private func resetGroupFindState() {
        currentEtapGroupFindPhases = []
        currentGroupFindPhaseIndex = 0
        currentEtapGroupFindQuestions = []
        currentGroupFindIndex = 0
        clearCurrentGroupFindQuestionState()
        groupFindMistakeGroups = [:]
        groupFindReviewItems = []
        currentGroupFindReviewQuestion = nil
        currentGroupFindReviewItemID = nil
        lastGroupFindReviewedGroupID = nil
        groupFindLastDistractorsByGroupID = [:]
    }

    // MARK: - Etap Lifecycle & Stage-Local Mistake Reviews

    private func resetFlashcardState() {
        flashcardRemainingCards = []
        flashcardInitialCardCount = 0
        flashcardUnknownGroupIDs = []
        isCurrentFlashcardFlipped = false
        flashcardUndoStack = []
    }

    private func enterFlashcardPhase(for etap: LevelEtap) {
        resetFlashcardState()
        let deck = makeFlashcardDeck(from: etap.allGroups)
        guard !deck.isEmpty else {
            completeCurrentEtap()
            return
        }
        flashcardRemainingCards = deck
        flashcardInitialCardCount = deck.count
        currentPhase = .flashcard
    }

    private func preparePracticeMatchStage(for existingEtap: LevelEtap) {
        let shouldIncludeMatch = !usesFlashcardScreening || existingEtap.groups.count >= minimumMatchGroupCount
        let freshMatchPhases = shouldIncludeMatch ? makeMatchPhases(from: existingEtap.groups) : []
        let etap = LevelEtap(
            number: existingEtap.number,
            allGroups: existingEtap.allGroups,
            groups: existingEtap.groups,
            matchPhases: freshMatchPhases,
            quizQuestionCount: existingEtap.quizQuestionCount,
            quizPhaseCount: existingEtap.quizPhaseCount,
            oddOneOutQuestionCount: existingEtap.oddOneOutQuestionCount,
            oddOneOutPhaseCount: existingEtap.oddOneOutPhaseCount,
            groupFindQuestionCount: existingEtap.groupFindQuestionCount,
            groupFindPhaseCount: existingEtap.groupFindPhaseCount
        )
        etaps[currentEtapIndex] = etap

        if !etap.matchPhases.isEmpty {
            currentEtapMatchPhases = etap.matchPhases
            startMatchSubPhase(at: 0)
        } else if etap.quizQuestionCount > 0 {
            enterQuizPhase()
        } else if etap.oddOneOutQuestionCount > 0 {
            enterOddOneOutPhase()
        } else if etap.groupFindQuestionCount > 0 {
            enterGroupFindPhase()
        } else {
            completeCurrentEtap()
        }
    }

    private func prepareCurrentEtap() {
        cancelPendingTasks()

        currentEtapMatchPhases = []
        currentMatchPhaseIndex = 0
        selectedTile = nil
        wrongTileIDs = []
        currentEtapQuizPhases = []
        currentQuizPhaseIndex = 0
        currentEtapQuizQuestions = []
        currentQuestionIndex = 0
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        matchReviewStageData = nil
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        resetOddOneOutState()
        resetGroupFindState()
        resetFlashcardState()

        guard etaps.indices.contains(currentEtapIndex) else {
            finishLevel()
            return
        }

        let existingEtap = etaps[currentEtapIndex]
        if usesFlashcardScreening {
            enterFlashcardPhase(for: existingEtap)
            return
        }

        preparePracticeMatchStage(for: existingEtap)
    }

    private func startMatchSubPhase(at index: Int) {
        guard currentEtapMatchPhases.indices.contains(index) else {
            enterQuizPhase()
            return
        }

        wrongResetTask?.cancel()
        selectedTile = nil
        wrongTileIDs = []
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        matchReviewStageData = nil

        let stage = currentEtapMatchPhases[index]
        currentMatchPhaseIndex = index
        currentPhase = .match
        remainingMatchPairs = stage.pairs
        activeMatchTiles = []
        matchedPairsInEtap = 0
        totalPairsInEtap = stage.pairs.count
        refillActivePairs(shuffleAll: true)
        matchLayoutRevision += 1
    }

    private func advanceMatchSubPhaseOrEnterQuiz() {
        if currentMatchPhaseIndex + 1 < currentEtapMatchPhases.count {
            let nextIndex = currentMatchPhaseIndex + 1
            onAdvanceTheme()
            savePhaseCheckpoint(
                etapIndex: currentEtapIndex,
                stage: .match,
                subPhaseIndex: nextIndex,
                stageSubPhaseCount: currentEtapMatchPhases.count,
                savedStagePhases: serializeMatchPhases(currentEtapMatchPhases)
            )
            startMatchSubPhase(at: nextIndex)
        } else {
            let previousEtapIndex = currentEtapIndex
            enterQuizPhase()
            guard !isLevelComplete, currentEtapIndex == previousEtapIndex else { return }

            switch currentPhase {
            case .quiz:
                onAdvanceTheme()
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .quiz,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapQuizPhases.count,
                    savedStagePhases: nil
                )
            case .oddOneOut:
                onAdvanceTheme()
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .oddOneOut,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapOddOneOutPhases.count,
                    savedStagePhases: nil
                )
            case .groupFind:
                onAdvanceTheme()
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .groupFind,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapGroupFindPhases.count,
                    savedStagePhases: nil
                )
            case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .quizMistakeReview, .oddOneOutMistakeReview, .groupFindMistakeReview:
                break
            }
        }
    }

    private func enterMatchMistakeReviewPhase() {
        wrongResetTask?.cancel()
        selectedTile = nil
        wrongTileIDs = []

        let reviewSeeds = Array(matchMistakePairs.values)
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []

        let reviewPairs = reviewSeeds.map { seed in
            makeMatchPair(group: seed.group, firstTerm: seed.firstTerm, secondTerm: seed.secondTerm)
        }.shuffled()

        guard !reviewPairs.isEmpty else {
            advanceMatchSubPhaseOrEnterQuiz()
            return
        }

        matchReviewStageData = MatchStageData(pairs: reviewPairs)
        currentPhase = .matchMistakeReview
        remainingMatchPairs = reviewPairs
        activeMatchTiles = []
        matchedPairsInEtap = 0
        totalPairsInEtap = reviewPairs.count
        refillActivePairs(shuffleAll: true)
        matchLayoutRevision += 1
    }

    private func enterQuizPhase() {
        wrongResetTask?.cancel()
        selectedTile = nil
        wrongTileIDs = []
        currentEtapMatchPhases = []
        currentMatchPhaseIndex = 0
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        matchReviewStageData = nil
        activeMatchTiles = []
        remainingMatchPairs = []
        matchedPairsInEtap = 0
        totalPairsInEtap = 0
        currentEtapQuizPhases = []
        currentQuizPhaseIndex = 0
        currentEtapQuizQuestions = []
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        quizMistakePairs = [:]
        currentQuestionIndex = 0

        guard let etap = currentEtap, etap.quizQuestionCount > 0 else {
            enterOddOneOutPhase()
            return
        }

        let builtPhases = buildQuizPhases(from: etap.groups)
        guard !builtPhases.isEmpty else {
            enterOddOneOutPhase()
            return
        }

        if builtPhases.count != etap.quizPhaseCount {
            etaps[currentEtapIndex] = LevelEtap(
                number: etap.number,
                allGroups: etap.allGroups,
                groups: etap.groups,
                matchPhases: etap.matchPhases,
                quizQuestionCount: etap.quizQuestionCount,
                quizPhaseCount: builtPhases.count,
                oddOneOutQuestionCount: etap.oddOneOutQuestionCount,
                oddOneOutPhaseCount: etap.oddOneOutPhaseCount,
                groupFindQuestionCount: etap.groupFindQuestionCount,
                groupFindPhaseCount: etap.groupFindPhaseCount
            )
        }

        currentEtapQuizPhases = builtPhases
        startQuizSubPhase(at: 0)
    }

    private func startQuizSubPhase(at index: Int) {
        guard currentEtapQuizPhases.indices.contains(index) else {
            enterOddOneOutPhase()
            return
        }

        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil

        currentQuizPhaseIndex = index
        currentEtapQuizQuestions = currentEtapQuizPhases[index]
        currentQuestionIndex = 0
        currentPhase = .quiz
    }

    private func advanceQuizSubPhaseOrEnterOddOneOut() {
        if currentQuizPhaseIndex + 1 < currentEtapQuizPhases.count {
            let nextIndex = currentQuizPhaseIndex + 1
            onAdvanceTheme()
            savePhaseCheckpoint(
                etapIndex: currentEtapIndex,
                stage: .quiz,
                subPhaseIndex: nextIndex,
                stageSubPhaseCount: currentEtapQuizPhases.count,
                savedStagePhases: serializeQuizPhases(currentEtapQuizPhases)
            )
            startQuizSubPhase(at: nextIndex)
        } else {
            let previousEtapIndex = currentEtapIndex
            enterOddOneOutPhase()
            guard !isLevelComplete,
                  currentEtapIndex == previousEtapIndex else {
                return
            }
            switch currentPhase {
            case .oddOneOut:
                onAdvanceTheme()
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .oddOneOut,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapOddOneOutPhases.count,
                    savedStagePhases: nil
                )
            case .groupFind:
                onAdvanceTheme()
                savePhaseCheckpoint(
                    etapIndex: currentEtapIndex,
                    stage: .groupFind,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: currentEtapGroupFindPhases.count,
                    savedStagePhases: nil
                )
            case .flashcard, .flashcardSummary, .match, .matchMistakeReview, .quiz, .quizMistakeReview, .oddOneOutMistakeReview, .groupFindMistakeReview:
                break
            }
        }
    }

    private func enterQuizMistakeReviewOrNextPhase() {
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        lastReviewedItemID = nil
        lastReviewedGroupID = nil

        let items = quizMistakePairs.values.map { seed in
            MistakeReviewItem(
                id: seed.pairKey,
                group: seed.group,
                firstTerm: seed.firstTerm,
                secondTerm: seed.secondTerm,
                preferredPromptID: seed.preferredPromptID,
                requiredCleanHits: quizReviewMasteryHits,
                cleanHits: 0
            )
        }
        quizMistakePairs = [:]

        guard !items.isEmpty else {
            advanceQuizSubPhaseOrEnterOddOneOut()
            return
        }

        mistakeReviewItems = items.shuffled()
        currentPhase = .quizMistakeReview
        pickNextReviewQuestion()
    }

    private func pickNextReviewQuestion() {
        let unmastered = mistakeReviewItems.filter { !$0.isMastered }
        guard !unmastered.isEmpty else {
            advanceQuizSubPhaseOrEnterOddOneOut()
            return
        }

        let previousGroup = lastReviewedGroupID.flatMap { library.group(withID: $0) }
        let nonConflicting = unmastered.filter { item in
            guard item.id != lastReviewedItemID else { return false }
            if let previousGroup {
                return !library.groupsConflict(previousGroup, item.group)
            }
            return true
        }
        let nonRepeatingItem = unmastered.filter { $0.id != lastReviewedItemID }
        let pool = !nonConflicting.isEmpty
            ? nonConflicting
            : (!nonRepeatingItem.isEmpty ? nonRepeatingItem : unmastered)

        guard let chosen = pool.randomElement() else {
            advanceQuizSubPhaseOrEnterOddOneOut()
            return
        }

        let pairTerms = [chosen.firstTerm, chosen.secondTerm]
        let prompt: SynonymTerm
        if let preferredID = chosen.preferredPromptID,
           let preferred = pairTerms.first(where: { $0.id == preferredID }) {
            prompt = preferred
        } else {
            prompt = chosen.firstTerm
        }
        let answer = prompt.id == chosen.firstTerm.id ? chosen.secondTerm : chosen.firstTerm

        var avoidingDistractorWords: Set<String> = []
        for item in unmastered where item.id != chosen.id {
            for term in item.group.terms {
                avoidingDistractorWords.insert(term.normalizedWord)
            }
        }

        lastReviewedItemID = chosen.id
        lastReviewedGroupID = chosen.group.id
        currentReviewItemID = chosen.id
        currentReviewQuestion = makeQuizQuestion(
            group: chosen.group,
            prompt: prompt,
            answer: answer,
            avoidingDistractorWords: avoidingDistractorWords
        )
    }

    private func enterOddOneOutPhase() {
        transitionTask?.cancel()
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        currentEtapQuizPhases = []
        currentQuizPhaseIndex = 0
        currentEtapQuizQuestions = []
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        resetOddOneOutState()

        guard let etap = currentEtap, etap.oddOneOutQuestionCount > 0 else {
            enterGroupFindPhase()
            return
        }

        let builtPhases = buildOddOneOutPhases(
            from: etap.groups,
            distractorGroups: etap.allGroups
        )
        guard !builtPhases.isEmpty else {
            enterGroupFindPhase()
            return
        }

        if builtPhases.count != etap.oddOneOutPhaseCount {
            etaps[currentEtapIndex] = LevelEtap(
                number: etap.number,
                allGroups: etap.allGroups,
                groups: etap.groups,
                matchPhases: etap.matchPhases,
                quizQuestionCount: etap.quizQuestionCount,
                quizPhaseCount: etap.quizPhaseCount,
                oddOneOutQuestionCount: etap.oddOneOutQuestionCount,
                oddOneOutPhaseCount: builtPhases.count,
                groupFindQuestionCount: etap.groupFindQuestionCount,
                groupFindPhaseCount: etap.groupFindPhaseCount
            )
        }

        currentEtapOddOneOutPhases = builtPhases
        startOddOneOutSubPhase(at: 0)
    }

    private func startOddOneOutSubPhase(at index: Int) {
        guard currentEtapOddOneOutPhases.indices.contains(index) else {
            enterGroupFindPhase()
            return
        }

        oddOneOutWrongCardIDs = []
        oddOneOutResolvedOddID = nil
        oddOneOutMistakePairs = [:]
        oddOneOutReviewItems = []
        currentOddOneOutReviewQuestion = nil
        currentOddOneOutReviewItemID = nil
        lastOddOneOutReviewedItemID = nil
        lastOddOneOutReviewedGroupID = nil
        lastOddOneOutReviewIntruderWord = nil
        oddOneOutLastIntruderByItemID = [:]

        currentOddOneOutPhaseIndex = index
        currentEtapOddOneOutQuestions = currentEtapOddOneOutPhases[index]
        currentOddOneOutIndex = 0
        currentPhase = .oddOneOut
    }

    private func advanceOddOneOutSubPhaseOrEnterGroupFind() {
        if currentOddOneOutPhaseIndex + 1 < currentEtapOddOneOutPhases.count {
            let nextIndex = currentOddOneOutPhaseIndex + 1
            onAdvanceTheme()
            savePhaseCheckpoint(
                etapIndex: currentEtapIndex,
                stage: .oddOneOut,
                subPhaseIndex: nextIndex,
                stageSubPhaseCount: currentEtapOddOneOutPhases.count,
                savedStagePhases: serializeOddOneOutPhases(currentEtapOddOneOutPhases)
            )
            startOddOneOutSubPhase(at: nextIndex)
        } else {
            let previousEtapIndex = currentEtapIndex
            enterGroupFindPhase()
            guard !isLevelComplete,
                  currentEtapIndex == previousEtapIndex,
                  currentPhase == .groupFind else {
                return
            }
            onAdvanceTheme()
            savePhaseCheckpoint(
                etapIndex: currentEtapIndex,
                stage: .groupFind,
                subPhaseIndex: 0,
                stageSubPhaseCount: currentEtapGroupFindPhases.count,
                savedStagePhases: nil
            )
        }
    }

    private func enterOddOneOutMistakeReviewOrNextPhase() {
        oddOneOutWrongCardIDs = []
        oddOneOutResolvedOddID = nil
        lastOddOneOutReviewedItemID = nil
        lastOddOneOutReviewedGroupID = nil
        lastOddOneOutReviewIntruderWord = nil

        let items = oddOneOutMistakePairs.values.map { seed in
            MistakeReviewItem(
                id: seed.pairKey,
                group: seed.group,
                firstTerm: seed.firstTerm,
                secondTerm: seed.secondTerm,
                preferredPromptID: nil,
                requiredCleanHits: oddOneOutReviewMasteryHits,
                cleanHits: 0
            )
        }
        oddOneOutMistakePairs = [:]

        guard !items.isEmpty else {
            advanceOddOneOutSubPhaseOrEnterGroupFind()
            return
        }

        oddOneOutReviewItems = items.shuffled()
        currentPhase = .oddOneOutMistakeReview
        pickNextOddOneOutReviewQuestion()
    }

    private func pickNextOddOneOutReviewQuestion() {
        let etapPool = currentEtap.map { makeTermPool(from: $0.allGroups) } ?? []

        while true {
            let unmastered = oddOneOutReviewItems.filter { !$0.isMastered }
            guard !unmastered.isEmpty else {
                advanceOddOneOutSubPhaseOrEnterGroupFind()
                return
            }

            let previousGroup = lastOddOneOutReviewedGroupID.flatMap { library.group(withID: $0) }
            let nonConflicting = unmastered.filter { item in
                guard item.id != lastOddOneOutReviewedItemID else { return false }
                if let previousGroup {
                    return !library.groupsConflict(previousGroup, item.group)
                }
                return true
            }
            let nonRepeatingItem = unmastered.filter { $0.id != lastOddOneOutReviewedItemID }
            let pool = !nonConflicting.isEmpty
                ? nonConflicting
                : (!nonRepeatingItem.isEmpty ? nonRepeatingItem : unmastered)

            guard let chosen = pool.randomElement(),
                  let itemIndex = oddOneOutReviewItems.firstIndex(where: { $0.id == chosen.id }) else {
                advanceOddOneOutSubPhaseOrEnterGroupFind()
                return
            }

            var avoidingWords: Set<String> = []
            if let lastForItem = oddOneOutLastIntruderByItemID[chosen.id] {
                avoidingWords.insert(lastForItem)
            }
            if let lastOverall = lastOddOneOutReviewIntruderWord {
                avoidingWords.insert(lastOverall)
            }

            var dummyUsage: [String: Int] = [:]
            guard let question = makeOddOneOutQuestion(
                group: chosen.group,
                first: chosen.firstTerm,
                second: chosen.secondTerm,
                etapPool: etapPool,
                intruderUsageCounts: &dummyUsage,
                avoidingWords: avoidingWords
            ) else {
                oddOneOutReviewItems[itemIndex].cleanHits = oddOneOutReviewItems[itemIndex].requiredCleanHits
                continue
            }

            oddOneOutLastIntruderByItemID[chosen.id] = question.oddTerm.normalizedWord
            lastOddOneOutReviewIntruderWord = question.oddTerm.normalizedWord
            lastOddOneOutReviewedItemID = chosen.id
            lastOddOneOutReviewedGroupID = chosen.group.id
            currentOddOneOutReviewItemID = chosen.id
            currentOddOneOutReviewQuestion = question
            return
        }
    }

    private func enterGroupFindPhase() {
        transitionTask?.cancel()
        wrongResetTask?.cancel()
        resetOddOneOutState()
        resetGroupFindState()

        guard let etap = currentEtap, etap.groupFindQuestionCount > 0 else {
            completeCurrentEtap()
            return
        }

        let builtPhases = buildGroupFindPhases(
            from: etap.groups,
            distractorGroups: etap.allGroups
        )
        guard !builtPhases.isEmpty else {
            completeCurrentEtap()
            return
        }

        if builtPhases.count != etap.groupFindPhaseCount {
            etaps[currentEtapIndex] = LevelEtap(
                number: etap.number,
                allGroups: etap.allGroups,
                groups: etap.groups,
                matchPhases: etap.matchPhases,
                quizQuestionCount: etap.quizQuestionCount,
                quizPhaseCount: etap.quizPhaseCount,
                oddOneOutQuestionCount: etap.oddOneOutQuestionCount,
                oddOneOutPhaseCount: etap.oddOneOutPhaseCount,
                groupFindQuestionCount: etap.groupFindQuestionCount,
                groupFindPhaseCount: builtPhases.count
            )
        }

        currentEtapGroupFindPhases = builtPhases
        startGroupFindSubPhase(at: 0)
    }

    private func startGroupFindSubPhase(at index: Int) {
        guard currentEtapGroupFindPhases.indices.contains(index) else {
            completeCurrentEtap()
            return
        }

        clearCurrentGroupFindQuestionState()
        groupFindMistakeGroups = [:]
        groupFindReviewItems = []
        currentGroupFindReviewQuestion = nil
        currentGroupFindReviewItemID = nil
        lastGroupFindReviewedGroupID = nil
        groupFindLastDistractorsByGroupID = [:]

        currentGroupFindPhaseIndex = index
        currentEtapGroupFindQuestions = currentEtapGroupFindPhases[index]
        currentGroupFindIndex = 0
        currentPhase = .groupFind
    }

    private func advanceGroupFindSubPhaseOrCompleteEtap() {
        if currentGroupFindPhaseIndex + 1 < currentEtapGroupFindPhases.count {
            let nextIndex = currentGroupFindPhaseIndex + 1
            onAdvanceTheme()
            savePhaseCheckpoint(
                etapIndex: currentEtapIndex,
                stage: .groupFind,
                subPhaseIndex: nextIndex,
                stageSubPhaseCount: currentEtapGroupFindPhases.count,
                savedStagePhases: nil,
                savedGroupFindPhases: serializeGroupFindPhases(currentEtapGroupFindPhases)
            )
            startGroupFindSubPhase(at: nextIndex)
        } else {
            completeCurrentEtap()
        }
    }

    private func enterGroupFindMistakeReviewOrCompleteEtap() {
        clearCurrentGroupFindQuestionState()
        lastGroupFindReviewedGroupID = nil

        let items = groupFindMistakeGroups.values.map { group in
            GroupFindReviewItem(
                id: group.id,
                group: group,
                requiredCleanHits: groupFindReviewMasteryHits,
                cleanHits: 0
            )
        }
        groupFindMistakeGroups = [:]

        guard !items.isEmpty else {
            advanceGroupFindSubPhaseOrCompleteEtap()
            return
        }

        groupFindReviewItems = items.shuffled()
        currentPhase = .groupFindMistakeReview
        pickNextGroupFindReviewQuestion()
    }

    private func pickNextGroupFindReviewQuestion() {
        let etapGroups = currentEtap?.allGroups ?? level.groups
        let phaseGroups = currentEtapGroupFindQuestions.map(\.group)
        let phaseTargetOptionCount = groupFindTargetOptionCount(
            for: phaseGroups.isEmpty ? groupFindReviewItems.map(\.group) : phaseGroups
        )

        while true {
            let unmastered = groupFindReviewItems.filter { !$0.isMastered }
            guard !unmastered.isEmpty else {
                advanceGroupFindSubPhaseOrCompleteEtap()
                return
            }

            let previousGroup = lastGroupFindReviewedGroupID.flatMap { library.group(withID: $0) }
            let nonConflicting = unmastered.filter { item in
                guard item.id != lastGroupFindReviewedGroupID else { return false }
                if let previousGroup {
                    return !library.groupsConflict(previousGroup, item.group)
                }
                return true
            }
            let nonRepeating = unmastered.filter { $0.id != lastGroupFindReviewedGroupID }
            let pool = !nonConflicting.isEmpty
                ? nonConflicting
                : (!nonRepeating.isEmpty ? nonRepeating : unmastered)

            guard let chosen = pool.randomElement(),
                  let itemIndex = groupFindReviewItems.firstIndex(where: { $0.id == chosen.id }) else {
                advanceGroupFindSubPhaseOrCompleteEtap()
                return
            }

            let avoidingWords = groupFindLastDistractorsByGroupID[chosen.id] ?? []
            var dummyUsage: [String: Int] = [:]
            guard let question = makeGroupFindQuestion(
                for: chosen.group,
                etapGroups: etapGroups,
                targetOptionCount: phaseTargetOptionCount,
                distractorUsageCounts: &dummyUsage,
                avoidingWords: avoidingWords
            ) else {
                groupFindReviewItems[itemIndex].cleanHits = groupFindReviewItems[itemIndex].requiredCleanHits
                continue
            }

            let distractorWords = Set(
                question.options
                    .filter { !question.targetTermIDs.contains($0.id) }
                    .map(\.normalizedWord)
            )
            groupFindLastDistractorsByGroupID[chosen.id] = distractorWords
            lastGroupFindReviewedGroupID = chosen.id
            currentGroupFindReviewItemID = chosen.id
            currentGroupFindReviewQuestion = question
            return
        }
    }

    private func completeCurrentEtap() {
        cancelPendingTasks()
        onAdvanceTheme()

        if usesFlashcardScreening, etaps.indices.contains(currentEtapIndex) {
            let finishedEtap = etaps[currentEtapIndex]
            let practicedCount = finishedEtap.groups.count
            let knownCount = max(0, finishedEtap.allGroups.count - practicedCount)
            levelKnownGroupCount += knownCount
            levelPracticedGroupCount += practicedCount
        }

        let finishedEtapNumber = currentEtapIndex + 1
        if currentEtapIndex + 1 < etaps.count {
            highestReachedEtapIndex = max(highestReachedEtapIndex, finishedEtapNumber)
            if usesFlashcardScreening {
                savePhaseCheckpoint(
                    etapIndex: finishedEtapNumber,
                    stage: .flashcard,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: 1,
                    savedStagePhases: nil
                )
            } else {
                let nextEtapMatchPhaseCount = max(1, etaps[finishedEtapNumber].matchPhaseCount)
                savePhaseCheckpoint(
                    etapIndex: finishedEtapNumber,
                    stage: .match,
                    subPhaseIndex: 0,
                    stageSubPhaseCount: nextEtapMatchPhaseCount,
                    savedStagePhases: nil
                )
            }

            currentEtapIndex += 1
            prepareCurrentEtap()
        } else {
            finishLevel()
        }
    }

    private func finishLevel() {
        cancelPendingTasks()
        currentEtapMatchPhases = []
        currentMatchPhaseIndex = 0
        currentEtapQuizPhases = []
        currentQuizPhaseIndex = 0
        currentEtapQuizQuestions = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        matchReviewStageData = nil
        hasPendingQuizAdvance = false
        resetOddOneOutState()
        resetGroupFindState()
        resetFlashcardState()
        isLevelComplete = true
        popBurstTrigger += 1
    }

    // MARK: - Match Streaming Refill

    private func refillActivePairs(shuffleAll: Bool) {
        guard currentPhase.isMatchStage else { return }

        var newlyAdded: [MatchTile] = []

        while (activeMatchTiles.count + newlyAdded.count) / 2 < targetVisiblePairs,
              let nextPair = popNextConflictFreePair(pendingAdditions: newlyAdded) {
            newlyAdded.append(nextPair.first)
            newlyAdded.append(nextPair.second)
        }

        guard !newlyAdded.isEmpty else { return }

        if shuffleAll {
            activeMatchTiles = newlyAdded.shuffled()
        } else {
            activeMatchTiles.append(contentsOf: newlyAdded)
        }
    }

    private func popNextConflictFreePair(pendingAdditions: [MatchTile]) -> MatchPair? {
        guard !remainingMatchPairs.isEmpty else { return nil }

        var activeGroupIDs: Set<String> = []
        for tile in activeMatchTiles {
            activeGroupIDs.insert(tile.groupID)
        }
        for tile in pendingAdditions {
            activeGroupIDs.insert(tile.groupID)
        }
        let activeGroups = activeGroupIDs.compactMap { library.group(withID: $0) }

        let conflictFreeIndices = remainingMatchPairs.indices.filter { idx in
            let candidateGroup = remainingMatchPairs[idx].group
            return !activeGroups.contains { library.groupsConflict($0, candidateGroup) }
        }

        guard !conflictFreeIndices.isEmpty else {
            // Never place a conflicting or duplicate-group pair onto the board while
            // another pair from the same group or conflict family is already visible.
            // Once the player matches the active pair, the held pair enters on the next refill.
            return nil
        }

        // Prioritize polysemous conflict families with >1 remaining queued pair so they
        // flow sequentially early instead of waiting until the tail of the phase.
        var bestIndex = conflictFreeIndices[0]
        var bestConflictLoad = 0

        for idx in conflictFreeIndices {
            let candidateGroup = remainingMatchPairs[idx].group
            let load = remainingMatchPairs.reduce(0) { acc, other in
                acc + (library.groupsConflict(candidateGroup, other.group) ? 1 : 0)
            }
            if load > bestConflictLoad {
                bestConflictLoad = load
                bestIndex = idx
            }
        }

        return remainingMatchPairs.remove(at: bestIndex)
    }

    // MARK: - Feedback & Timers

    private func registerSuccess(
        incrementCompletedSteps: Bool,
        incrementStreak: Bool = true
    ) {
        if incrementCompletedSteps {
            completedSteps += 1
        }
        if incrementStreak {
            streak += 1
            maxStreak = max(maxStreak, streak)
        }
    }

    private func registerMistake() {
        streak = 0
        mistakes += 1
    }

    private func scheduleWrongTileReset() {
        wrongResetTask?.cancel()
        wrongResetTask = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            wrongTileIDs = []
        }
    }

    private func scheduleGroupFindFeedbackReset() {
        wrongResetTask?.cancel()
        wrongResetTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            if !groupFindIsResolved {
                groupFindFeedback = nil
            }
        }
    }

    private func schedulePhaseAdvanceToMatchMistakeReview(delayMilliseconds: Int = 180) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, currentPhase.isMatchStage else { return }
            enterMatchMistakeReviewPhase()
        }
    }

    private func scheduleAdvanceAfterMatchSubPhase(delayMilliseconds: Int = 180) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, currentPhase.isMatchStage else { return }
            advanceMatchSubPhaseOrEnterQuiz()
        }
    }

    private func advanceStandardQuizNow() {
        guard currentPhase == .quiz else { return }
        hasPendingQuizAdvance = false
        selectedCorrectOptionID = nil
        selectedWrongOptionIDs = []

        if currentQuestionIndex + 1 < currentEtapQuizQuestions.count {
            currentQuestionIndex += 1
        } else {
            enterQuizMistakeReviewOrNextPhase()
        }
    }

    private func advanceReviewQuizNow() {
        guard currentPhase == .quizMistakeReview else { return }
        hasPendingQuizAdvance = false
        selectedCorrectOptionID = nil
        selectedWrongOptionIDs = []
        pickNextReviewQuestion()
    }

    private func advanceStandardOddOneOutNow() {
        guard currentPhase == .oddOneOut else { return }
        oddOneOutResolvedOddID = nil
        oddOneOutWrongCardIDs = []

        if currentOddOneOutIndex + 1 < currentEtapOddOneOutQuestions.count {
            currentOddOneOutIndex += 1
        } else {
            enterOddOneOutMistakeReviewOrNextPhase()
        }
    }

    private func advanceReviewOddOneOutNow() {
        guard currentPhase == .oddOneOutMistakeReview else { return }
        oddOneOutResolvedOddID = nil
        oddOneOutWrongCardIDs = []
        pickNextOddOneOutReviewQuestion()
    }

    private func advanceStandardGroupFindNow() {
        guard currentPhase == .groupFind else { return }
        clearCurrentGroupFindQuestionState()

        if currentGroupFindIndex + 1 < currentEtapGroupFindQuestions.count {
            currentGroupFindIndex += 1
        } else {
            enterGroupFindMistakeReviewOrCompleteEtap()
        }
    }

    private func advanceReviewGroupFindNow() {
        guard currentPhase == .groupFindMistakeReview else { return }
        clearCurrentGroupFindQuestionState()
        pickNextGroupFindReviewQuestion()
    }

    private func scheduleQuizAdvance(delayMilliseconds: Int) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled else { return }
            advanceStandardQuizNow()
        }
    }

    private func scheduleReviewAdvance(delayMilliseconds: Int) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled else { return }
            advanceReviewQuizNow()
        }
    }

    private func scheduleOddOneOutAdvance(delayMilliseconds: Int) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled else { return }
            advanceStandardOddOneOutNow()
        }
    }

    private func scheduleOddOneOutReviewAdvance(delayMilliseconds: Int) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled else { return }
            advanceReviewOddOneOutNow()
        }
    }

    private func scheduleGroupFindAdvance(delayMilliseconds: Int) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled else { return }
            advanceStandardGroupFindNow()
        }
    }

    private func scheduleGroupFindReviewAdvance(delayMilliseconds: Int) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled else { return }
            advanceReviewGroupFindNow()
        }
    }

    func cancelPendingTasks() {
        transitionTask?.cancel()
        wrongResetTask?.cancel()
    }

    // MARK: - Etap, Flashcard, Match & Quiz Generation

    private func buildEtaps(from rounds: [[SynonymGroup]]) -> [LevelEtap] {
        rounds.enumerated().compactMap { index, chunk in
            guard !chunk.isEmpty else { return nil }
            let matchPhases = makeMatchPhases(from: chunk)
            let quizCount = chunk.reduce(0) { $0 + $1.quizQuestionCount }
            let quizPhaseCount = quizCount > 0 ? EtapPhasePlanner.quizPhaseCount(for: chunk) : 0
            let oddOneOutEligibleGroups = chunk.filter { hasNonConflictingOddCandidate(for: $0) }
            let oddOneOutCount = oddOneOutEligibleGroups.reduce(0) { $0 + $1.pairCombinationCount }
            let oddOneOutPhaseCount = oddOneOutCount > 0
                ? EtapPhasePlanner.pairPhaseCount(for: oddOneOutEligibleGroups)
                : 0
            let etapGroupFindTargetOptionCount = groupFindTargetOptionCount(for: chunk)
            let groupFindEligibleGroups = chunk.filter {
                hasEnoughGroupFindDistractors(for: $0, targetOptionCount: etapGroupFindTargetOptionCount)
            }
            let groupFindCount = groupFindEligibleGroups.count
            let groupFindPhaseCount = groupFindCount > 0
                ? EtapPhasePlanner.groupFindPhaseCount(for: groupFindEligibleGroups)
                : 0
            return LevelEtap(
                number: index + 1,
                allGroups: chunk,
                groups: chunk,
                matchPhases: matchPhases,
                quizQuestionCount: quizCount,
                quizPhaseCount: quizPhaseCount,
                oddOneOutQuestionCount: oddOneOutCount,
                oddOneOutPhaseCount: oddOneOutPhaseCount,
                groupFindQuestionCount: groupFindCount,
                groupFindPhaseCount: groupFindPhaseCount
            )
        }
    }

    private func makePracticeEtap(
        number: Int,
        allGroups: [SynonymGroup],
        practiceGroups: [SynonymGroup]
    ) -> LevelEtap {
        let shouldIncludeMatch = practiceGroups.count >= minimumMatchGroupCount
        let matchPhases = shouldIncludeMatch ? makeMatchPhases(from: practiceGroups) : []
        let quizCount = practiceGroups.reduce(0) { $0 + $1.quizQuestionCount }
        let quizPhaseCount = quizCount > 0 ? EtapPhasePlanner.quizPhaseCount(for: practiceGroups) : 0
        let oddOneOutEligibleGroups = practiceGroups.filter { hasNonConflictingOddCandidate(for: $0) }
        let oddOneOutCount = oddOneOutEligibleGroups.reduce(0) { $0 + $1.pairCombinationCount }
        let oddOneOutPhaseCount = oddOneOutCount > 0
            ? EtapPhasePlanner.pairPhaseCount(for: oddOneOutEligibleGroups)
            : 0
        let practiceGroupFindTargetOptionCount = groupFindTargetOptionCount(for: practiceGroups)
        let groupFindEligibleGroups = practiceGroups.filter {
            hasEnoughGroupFindDistractors(for: $0, targetOptionCount: practiceGroupFindTargetOptionCount)
        }
        let groupFindCount = groupFindEligibleGroups.count
        let groupFindPhaseCount = groupFindCount > 0
            ? EtapPhasePlanner.groupFindPhaseCount(for: groupFindEligibleGroups)
            : 0

        return LevelEtap(
            number: number,
            allGroups: allGroups,
            groups: practiceGroups,
            matchPhases: matchPhases,
            quizQuestionCount: quizCount,
            quizPhaseCount: quizPhaseCount,
            oddOneOutQuestionCount: oddOneOutCount,
            oddOneOutPhaseCount: oddOneOutPhaseCount,
            groupFindQuestionCount: groupFindCount,
            groupFindPhaseCount: groupFindPhaseCount
        )
    }

    private func makeFlashcardDeck(from groups: [SynonymGroup]) -> [FlashcardCard] {
        var cards: [FlashcardCard] = []
        cards.reserveCapacity(groups.reduce(0) { $0 + $1.terms.count })

        for group in groups where group.terms.count >= 2 {
            for term in group.terms {
                cards.append(FlashcardCard(group: group, frontTerm: term))
            }
        }

        return orderFlashcardCards(cards)
    }

    private func orderFlashcardCards(_ cards: [FlashcardCard]) -> [FlashcardCard] {
        guard cards.count > 2 else { return cards.shuffled() }

        var remaining = cards.shuffled()
        var ordered: [FlashcardCard] = []
        ordered.reserveCapacity(remaining.count)

        while !remaining.isEmpty {
            let candidateIndices = selectNonConflictingFlashcardIndices(
                in: remaining,
                alreadyOrdered: ordered
            )

            // Prioritize groups with the most remaining cards/conflicts so multi-term groups
            // stay well spaced across the deck instead of bunching at the tail.
            var bestIndex = candidateIndices[0]
            var bestLoad = 0

            for idx in candidateIndices {
                let candidateGroup = remaining[idx].group
                let load = remaining.reduce(0) { acc, other in
                    acc + (library.groupsConflict(candidateGroup, other.group) ? 1 : 0)
                }
                if load > bestLoad {
                    bestLoad = load
                    bestIndex = idx
                }
            }

            ordered.append(remaining.remove(at: bestIndex))
        }

        return ordered
    }

    private func selectNonConflictingFlashcardIndices(
        in remaining: [FlashcardCard],
        alreadyOrdered: [FlashcardCard]
    ) -> [Int] {
        for windowSize in [3, 2, 1] {
            guard !alreadyOrdered.isEmpty else { break }
            let recentSlice = alreadyOrdered.suffix(min(windowSize, alreadyOrdered.count))
            let recentGroups = recentSlice.map(\.group)

            let filtered = remaining.indices.filter { idx in
                let candidateGroup = remaining[idx].group
                return !recentGroups.contains { library.groupsConflict($0, candidateGroup) }
            }

            if !filtered.isEmpty {
                return filtered
            }
        }

        return Array(remaining.indices)
    }

    private func makeMatchPhases(from groups: [SynonymGroup]) -> [MatchStageData] {
        let buckets = EtapPhasePlanner.buildPairPhaseBuckets(from: groups) { lhs, rhs in
            library.groupsConflict(lhs, rhs)
        }
        return buckets.compactMap { entries in
            let pairs = entries.map { entry in
                makeMatchPair(
                    group: entry.group,
                    firstTerm: entry.firstTerm,
                    secondTerm: entry.secondTerm
                )
            }
            return pairs.isEmpty ? nil : MatchStageData(pairs: pairs)
        }
    }

    private func makeMatchPair(
        group: SynonymGroup,
        firstTerm: SynonymTerm,
        secondTerm: SynonymTerm
    ) -> MatchPair {
        let swapOrder = Bool.random()
        let left = swapOrder ? secondTerm : firstTerm
        let right = swapOrder ? firstTerm : secondTerm
        return MatchPair(
            group: group,
            first: MatchTile(groupID: group.id, term: left, partnerTerm: right),
            second: MatchTile(groupID: group.id, term: right, partnerTerm: left)
        )
    }

    private func buildQuizPhases(from groups: [SynonymGroup]) -> [[QuizQuestion]] {
        let buckets = EtapPhasePlanner.buildQuizPhaseBuckets(from: groups) { lhs, rhs in
            library.groupsConflict(lhs, rhs)
        }
        return buckets.compactMap { entries in
            let questions = entries.map { entry in
                makeQuizQuestion(
                    group: entry.group,
                    prompt: entry.firstTerm,
                    answer: entry.secondTerm
                )
            }
            guard !questions.isEmpty else { return nil }
            return orderQuizQuestions(questions)
        }
    }

    private func orderQuizQuestions(_ questions: [QuizQuestion]) -> [QuizQuestion] {
        guard questions.count > 2 else { return questions.shuffled() }

        var remaining = questions.shuffled()
        var ordered: [QuizQuestion] = []
        ordered.reserveCapacity(remaining.count)

        while !remaining.isEmpty {
            let candidateIndices = selectNonConflictingQuizIndices(
                in: remaining,
                alreadyOrdered: ordered
            )

            var bestIndex = candidateIndices[0]
            var bestLoad = 0

            for idx in candidateIndices {
                guard let candidateGroup = library.group(withID: remaining[idx].groupID) else {
                    continue
                }
                let load = remaining.reduce(0) { acc, other in
                    guard let otherGroup = library.group(withID: other.groupID) else {
                        return acc + (other.groupID == candidateGroup.id ? 1 : 0)
                    }
                    return acc + (library.groupsConflict(candidateGroup, otherGroup) ? 1 : 0)
                }
                if load > bestLoad {
                    bestLoad = load
                    bestIndex = idx
                }
            }

            ordered.append(remaining.remove(at: bestIndex))
        }

        return ordered
    }

    private func selectNonConflictingQuizIndices(
        in remaining: [QuizQuestion],
        alreadyOrdered: [QuizQuestion]
    ) -> [Int] {
        for windowSize in [2, 1] {
            guard !alreadyOrdered.isEmpty else { break }
            let recentSlice = alreadyOrdered.suffix(min(windowSize, alreadyOrdered.count))
            let recentGroups = recentSlice.compactMap { library.group(withID: $0.groupID) }
            let recentGroupIDs = Set(recentSlice.map(\.groupID))

            let filtered = remaining.indices.filter { idx in
                let candidateGroupID = remaining[idx].groupID
                if recentGroupIDs.contains(candidateGroupID) {
                    return false
                }
                guard let candidateGroup = library.group(withID: candidateGroupID) else {
                    return true
                }
                return !recentGroups.contains { library.groupsConflict($0, candidateGroup) }
            }

            if !filtered.isEmpty {
                return filtered
            }
        }

        return Array(remaining.indices)
    }

    private func makeQuizQuestion(
        group: SynonymGroup,
        prompt: SynonymTerm,
        answer: SynonymTerm,
        avoidingDistractorWords: Set<String> = []
    ) -> QuizQuestion {
        var options: [SynonymTerm] = [answer]
        var seenWords: Set<String> = [answer.normalizedWord, prompt.normalizedWord]

        func appendRandomDistractors(
            from pool: [(groupID: String, term: SynonymTerm)],
            respectAvoidList: Bool
        ) {
            guard !pool.isEmpty, options.count < 4 else { return }
            let maxAttempts = min(pool.count * 2, 48)
            for _ in 0..<maxAttempts {
                guard options.count < 4 else { return }
                let entry = pool[Int.random(in: 0..<pool.count)]
                guard entry.groupID != group.id else { continue }
                let candidate = entry.term
                if respectAvoidList && avoidingDistractorWords.contains(candidate.normalizedWord) {
                    continue
                }
                guard !seenWords.contains(candidate.normalizedWord),
                      !library.areRelated(prompt, candidate),
                      !library.areRelated(answer, candidate) else {
                    continue
                }
                seenWords.insert(candidate.normalizedWord)
                options.append(candidate)
            }

            if options.count < 4 {
                for entry in pool.shuffled() {
                    guard options.count < 4 else { break }
                    guard entry.groupID != group.id else { continue }
                    let candidate = entry.term
                    if respectAvoidList && avoidingDistractorWords.contains(candidate.normalizedWord) {
                        continue
                    }
                    guard !seenWords.contains(candidate.normalizedWord),
                          !library.areRelated(prompt, candidate),
                          !library.areRelated(answer, candidate) else {
                        continue
                    }
                    seenWords.insert(candidate.normalizedWord)
                    options.append(candidate)
                }
            }
        }

        if !avoidingDistractorWords.isEmpty {
            appendRandomDistractors(from: levelTermPool, respectAvoidList: true)
            if options.count < 4 {
                appendRandomDistractors(from: globalTermPool, respectAvoidList: true)
            }
        }
        if options.count < 4 {
            appendRandomDistractors(from: levelTermPool, respectAvoidList: false)
        }
        if options.count < 4 {
            appendRandomDistractors(from: globalTermPool, respectAvoidList: false)
        }

        return QuizQuestion(
            groupID: group.id,
            prompt: prompt,
            correctAnswer: answer,
            options: options.shuffled()
        )
    }

    // MARK: - Odd-One-Out Generation

    private func makeTermPool(from groups: [SynonymGroup]) -> [(groupID: String, term: SynonymTerm)] {
        groups.flatMap { group in
            group.terms.map { (group.id, $0) }
        }
    }

    private func hasNonConflictingOddCandidate(for group: SynonymGroup) -> Bool {
        guard group.terms.count >= 2 else { return false }
        if level.groups.contains(where: { !library.groupsConflict(group, $0) }) {
            return true
        }
        return library.groups.contains(where: { !library.groupsConflict(group, $0) })
    }

    private func buildOddOneOutPhases(
        from groups: [SynonymGroup],
        distractorGroups: [SynonymGroup]? = nil
    ) -> [[OddOneOutQuestion]] {
        let eligibleGroups = groups.filter { hasNonConflictingOddCandidate(for: $0) }
        guard !eligibleGroups.isEmpty else { return [] }

        let etapPool = makeTermPool(from: distractorGroups ?? groups)
        var intruderUsageCounts: [String: Int] = [:]
        let buckets = EtapPhasePlanner.buildPairPhaseBuckets(from: eligibleGroups) { lhs, rhs in
            library.groupsConflict(lhs, rhs)
        }

        return buckets.compactMap { entries in
            var questions: [OddOneOutQuestion] = []
            questions.reserveCapacity(entries.count)

            for entry in entries {
                if let question = makeOddOneOutQuestion(
                    group: entry.group,
                    first: entry.firstTerm,
                    second: entry.secondTerm,
                    etapPool: etapPool,
                    intruderUsageCounts: &intruderUsageCounts
                ) {
                    questions.append(question)
                }
            }

            guard !questions.isEmpty else { return nil }
            return orderOddOneOutQuestions(questions)
        }
    }

    private func makeOddOneOutQuestion(
        group: SynonymGroup,
        first: SynonymTerm,
        second: SynonymTerm,
        etapPool: [(groupID: String, term: SynonymTerm)],
        intruderUsageCounts: inout [String: Int],
        avoidingWords: Set<String> = []
    ) -> OddOneOutQuestion? {
        guard let oddTerm = pickOddTerm(
            for: group,
            first: first,
            second: second,
            etapPool: etapPool,
            usageCounts: intruderUsageCounts,
            avoidingWords: avoidingWords
        ) else {
            return nil
        }

        intruderUsageCounts[oddTerm.normalizedWord, default: 0] += 1

        return OddOneOutQuestion(
            groupID: group.id,
            synonymFirst: first,
            synonymSecond: second,
            oddTerm: oddTerm,
            cards: [first, second, oddTerm].shuffled()
        )
    }

    private func pickOddTerm(
        for group: SynonymGroup,
        first: SynonymTerm,
        second: SynonymTerm,
        etapPool: [(groupID: String, term: SynonymTerm)],
        usageCounts: [String: Int],
        avoidingWords: Set<String>
    ) -> SynonymTerm? {
        let pools = [etapPool, levelTermPool, globalTermPool]

        for pool in pools {
            let validCandidates = pool.filter { entry in
                guard entry.groupID != group.id else { return false }
                let candidate = entry.term
                guard candidate.normalizedWord != first.normalizedWord,
                      candidate.normalizedWord != second.normalizedWord,
                      !library.areRelated(first, candidate),
                      !library.areRelated(second, candidate) else {
                    return false
                }
                if let candidateGroup = library.group(withID: entry.groupID),
                   library.groupsConflict(group, candidateGroup) {
                    return false
                }
                return true
            }

            guard !validCandidates.isEmpty else { continue }

            let preferred = validCandidates.filter { !avoidingWords.contains($0.term.normalizedWord) }
            let source = preferred.isEmpty ? validCandidates : preferred
            let minUsage = source.map { usageCounts[$0.term.normalizedWord, default: 0] }.min() ?? 0
            let leastUsed = source.filter { usageCounts[$0.term.normalizedWord, default: 0] == minUsage }
            if let chosen = leastUsed.randomElement() {
                return chosen.term
            }
        }

        return nil
    }

    private func orderOddOneOutQuestions(_ questions: [OddOneOutQuestion]) -> [OddOneOutQuestion] {
        guard questions.count > 2 else { return questions.shuffled() }

        var remaining = questions.shuffled()
        var ordered: [OddOneOutQuestion] = []
        ordered.reserveCapacity(remaining.count)

        while !remaining.isEmpty {
            let nonConflictingIndices = selectNonConflictingOddOneOutIndices(
                in: remaining,
                alreadyOrdered: ordered
            )
            let lastIntruderWord = ordered.last?.oddTerm.normalizedWord
            let distinctIntruderIndices = nonConflictingIndices.filter { idx in
                remaining[idx].oddTerm.normalizedWord != lastIntruderWord
            }
            let candidateIndices = distinctIntruderIndices.isEmpty ? nonConflictingIndices : distinctIntruderIndices

            var bestIndex = candidateIndices[0]
            var bestLoad = 0

            for idx in candidateIndices {
                guard let candidateGroup = library.group(withID: remaining[idx].groupID) else {
                    continue
                }
                let load = remaining.reduce(0) { acc, other in
                    guard let otherGroup = library.group(withID: other.groupID) else {
                        return acc + (other.groupID == candidateGroup.id ? 1 : 0)
                    }
                    return acc + (library.groupsConflict(candidateGroup, otherGroup) ? 1 : 0)
                }
                if load > bestLoad {
                    bestLoad = load
                    bestIndex = idx
                }
            }

            ordered.append(remaining.remove(at: bestIndex))
        }

        return ordered
    }

    private func selectNonConflictingOddOneOutIndices(
        in remaining: [OddOneOutQuestion],
        alreadyOrdered: [OddOneOutQuestion]
    ) -> [Int] {
        for windowSize in [2, 1] {
            guard !alreadyOrdered.isEmpty else { break }
            let recentSlice = alreadyOrdered.suffix(min(windowSize, alreadyOrdered.count))
            let recentGroups = recentSlice.compactMap { library.group(withID: $0.groupID) }
            let recentGroupIDs = Set(recentSlice.map(\.groupID))

            let filtered = remaining.indices.filter { idx in
                let candidateGroupID = remaining[idx].groupID
                if recentGroupIDs.contains(candidateGroupID) {
                    return false
                }
                guard let candidateGroup = library.group(withID: candidateGroupID) else {
                    return true
                }
                return !recentGroups.contains { library.groupsConflict($0, candidateGroup) }
            }

            if !filtered.isEmpty {
                return filtered
            }
        }

        return Array(remaining.indices)
    }

    // MARK: - Group-Find ("Grubu Bul") Generation

    /// Fixed button count for every Group-Find question in a given sub-phase (`2 * maxGroupSize`),
    /// computed per sub-phase so phases without large synonym families never inflate to an
    /// earlier phase's or etap's button count.
    private func groupFindTargetOptionCount(for groups: [SynonymGroup]) -> Int {
        let maxGroupSize = groups.map(\.terms.count).max() ?? 2
        return max(2, maxGroupSize) * 2
    }

    private func requiredGroupFindDistractorCount(
        for group: SynonymGroup,
        targetOptionCount: Int
    ) -> Int {
        let targetCount = max(targetOptionCount, group.terms.count * 2)
        return targetCount - group.terms.count
    }

    private func hasEnoughGroupFindDistractors(
        for group: SynonymGroup,
        targetOptionCount: Int
    ) -> Bool {
        guard group.terms.count >= 2 else { return false }
        let needed = requiredGroupFindDistractorCount(
            for: group,
            targetOptionCount: targetOptionCount
        )

        var chosenGroups: [SynonymGroup] = [group]
        chosenGroups.reserveCapacity(needed + 1)

        for pool in [level.groups, library.groups] {
            for candidate in pool where !candidate.terms.isEmpty {
                if !chosenGroups.contains(where: { library.groupsConflict($0, candidate) }) {
                    chosenGroups.append(candidate)
                    if chosenGroups.count - 1 >= needed {
                        return true
                    }
                }
            }
        }

        return false
    }

    private func buildGroupFindPhases(
        from groups: [SynonymGroup],
        distractorGroups: [SynonymGroup]? = nil
    ) -> [[GroupFindQuestion]] {
        let etapTargetOptionCount = groupFindTargetOptionCount(for: groups)
        let eligibleGroups = groups.filter {
            hasEnoughGroupFindDistractors(for: $0, targetOptionCount: etapTargetOptionCount)
        }
        guard !eligibleGroups.isEmpty else { return [] }

        let etapGroups = distractorGroups ?? groups
        var distractorUsageCounts: [String: Int] = [:]
        let buckets = EtapPhasePlanner.buildGroupFindPhaseBuckets(from: eligibleGroups) { lhs, rhs in
            library.groupsConflict(lhs, rhs)
        }

        return buckets.compactMap { bucketGroups in
            let phaseTargetOptionCount = groupFindTargetOptionCount(for: bucketGroups)
            var questions: [GroupFindQuestion] = []
            questions.reserveCapacity(bucketGroups.count)

            for group in bucketGroups {
                if let question = makeGroupFindQuestion(
                    for: group,
                    etapGroups: etapGroups,
                    targetOptionCount: phaseTargetOptionCount,
                    distractorUsageCounts: &distractorUsageCounts
                ) {
                    questions.append(question)
                }
            }

            guard !questions.isEmpty else { return nil }
            return orderGroupFindQuestions(questions)
        }
    }

    private func makeGroupFindQuestion(
        for group: SynonymGroup,
        etapGroups: [SynonymGroup],
        targetOptionCount: Int,
        distractorUsageCounts: inout [String: Int],
        avoidingWords: Set<String> = []
    ) -> GroupFindQuestion? {
        guard let distractors = pickGroupFindDistractors(
            for: group,
            etapGroups: etapGroups,
            targetOptionCount: targetOptionCount,
            usageCounts: distractorUsageCounts,
            avoidingWords: avoidingWords
        ) else {
            return nil
        }

        for term in distractors {
            distractorUsageCounts[term.normalizedWord, default: 0] += 1
        }

        let options = (group.terms + distractors).shuffled()
        return GroupFindQuestion(group: group, options: options)
    }

    /// Selects `requiredGroupFindDistractorCount(for:targetOptionCount:)` distractors so every
    /// Group-Find question in the active sub-phase renders the same `2 * maxGroupSize` button
    /// count. Distractors are mutually conflict-free with both the target group and each other
    /// (at most 1 term per distractor group and no related words), guaranteeing a unique synonym
    /// group on screen.
    private func pickGroupFindDistractors(
        for group: SynonymGroup,
        etapGroups: [SynonymGroup],
        targetOptionCount: Int,
        usageCounts: [String: Int],
        avoidingWords: Set<String>
    ) -> [SynonymTerm]? {
        guard group.terms.count >= 2 else { return nil }
        let needed = requiredGroupFindDistractorCount(
            for: group,
            targetOptionCount: targetOptionCount
        )

        var chosenTerms: [SynonymTerm] = []
        chosenTerms.reserveCapacity(needed)
        var chosenGroups: [SynonymGroup] = [group]
        chosenGroups.reserveCapacity(needed + 1)
        var chosenWords: Set<String> = Set(group.terms.map(\.normalizedWord))

        func canSelect(candidateGroup: SynonymGroup, term: SynonymTerm) -> Bool {
            guard !chosenWords.contains(term.normalizedWord) else { return false }
            guard !chosenGroups.contains(where: { library.groupsConflict($0, candidateGroup) }) else {
                return false
            }
            for targetTerm in group.terms where library.areRelated(targetTerm, term) {
                return false
            }
            for existingTerm in chosenTerms where library.areRelated(existingTerm, term) {
                return false
            }
            return true
        }

        func fill(from candidateGroups: [SynonymGroup], respectAvoidList: Bool) {
            while chosenTerms.count < needed {
                var validEntries: [(group: SynonymGroup, term: SynonymTerm)] = []

                for candidateGroup in candidateGroups {
                    guard !chosenGroups.contains(where: { library.groupsConflict($0, candidateGroup) }) else {
                        continue
                    }
                    for term in candidateGroup.terms {
                        if respectAvoidList && avoidingWords.contains(term.normalizedWord) {
                            continue
                        }
                        if canSelect(candidateGroup: candidateGroup, term: term) {
                            validEntries.append((candidateGroup, term))
                        }
                    }
                }

                guard !validEntries.isEmpty else { break }

                let minUsage = validEntries.map { usageCounts[$0.term.normalizedWord, default: 0] }.min() ?? 0
                let leastUsed = validEntries.filter { usageCounts[$0.term.normalizedWord, default: 0] == minUsage }
                guard let picked = leastUsed.randomElement() else { break }

                chosenGroups.append(picked.group)
                chosenTerms.append(picked.term)
                chosenWords.insert(picked.term.normalizedWord)
            }
        }

        let pools = [etapGroups, level.groups, library.groups]
        if !avoidingWords.isEmpty {
            for pool in pools where chosenTerms.count < needed {
                fill(from: pool, respectAvoidList: true)
            }
        }
        for pool in pools where chosenTerms.count < needed {
            fill(from: pool, respectAvoidList: false)
        }

        return chosenTerms.count == needed ? chosenTerms : nil
    }

    private func orderGroupFindQuestions(_ questions: [GroupFindQuestion]) -> [GroupFindQuestion] {
        guard questions.count > 2 else { return questions.shuffled() }

        var remaining = questions.shuffled()
        var ordered: [GroupFindQuestion] = []
        ordered.reserveCapacity(remaining.count)

        while !remaining.isEmpty {
            let candidateIndices = selectNonConflictingGroupFindIndices(
                in: remaining,
                alreadyOrdered: ordered
            )

            var bestIndex = candidateIndices[0]
            var bestLoad = 0

            for idx in candidateIndices {
                let candidateGroup = remaining[idx].group
                let load = remaining.reduce(0) { acc, other in
                    acc + (library.groupsConflict(candidateGroup, other.group) ? 1 : 0)
                }
                if load > bestLoad {
                    bestLoad = load
                    bestIndex = idx
                }
            }

            ordered.append(remaining.remove(at: bestIndex))
        }

        return ordered
    }

    private func selectNonConflictingGroupFindIndices(
        in remaining: [GroupFindQuestion],
        alreadyOrdered: [GroupFindQuestion]
    ) -> [Int] {
        for windowSize in [2, 1] {
            guard !alreadyOrdered.isEmpty else { break }
            let recentSlice = alreadyOrdered.suffix(min(windowSize, alreadyOrdered.count))
            let recentGroups = recentSlice.map(\.group)
            let recentGroupIDs = Set(recentSlice.map(\.groupID))

            let filtered = remaining.indices.filter { idx in
                let candidate = remaining[idx]
                if recentGroupIDs.contains(candidate.groupID) {
                    return false
                }
                return !recentGroups.contains { library.groupsConflict($0, candidate.group) }
            }

            if !filtered.isEmpty {
                return filtered
            }
        }

        return Array(remaining.indices)
    }
}
