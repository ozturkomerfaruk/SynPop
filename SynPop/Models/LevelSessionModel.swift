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

    private let targetVisiblePairs = 7
    private let quizReviewMasteryHits = 1
    private let oddOneOutReviewMasteryHits = 1

    private(set) var sessionID = UUID()
    private(set) var etaps: [LevelEtap] = []
    private(set) var currentEtapIndex = 0
    private(set) var currentPhase: EtapPhase = .match

    // Streaming Match state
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
    private var completedMatchPairKeysInRound: Set<String> = []

    // Quiz state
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

    // Odd-One-Out & Stage-local mistake review state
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

    // Progress & Visual Feedback
    private(set) var completedSteps = 0
    private(set) var totalSteps = 1
    private(set) var streak = 0
    private(set) var maxStreak = 0
    private(set) var mistakes = 0
    private(set) var isLevelComplete = false

    private(set) var popBurstTrigger = 0
    private(set) var popCallout = ""
    private(set) var popCalloutID = 0
    private(set) var shakeTrigger = 0

    private var transitionTask: Task<Void, Never>?
    private var wrongResetTask: Task<Void, Never>?

    init(
        level: GameLevel,
        library: WordLibrary,
        checkpoint: LevelCheckpoint? = nil,
        onSaveCheckpoint: @escaping (LevelCheckpoint) -> Void = { _ in }
    ) {
        self.level = level
        self.library = library
        self.onSaveCheckpoint = onSaveCheckpoint

        if let checkpoint, startFromCheckpoint(checkpoint) {
            return
        }

        restart()
    }

    var currentEtap: LevelEtap? {
        guard !isLevelComplete, etaps.indices.contains(currentEtapIndex) else { return nil }
        return etaps[currentEtapIndex]
    }

    var currentMode: GameMode {
        currentPhase.mode
    }

    var isMatchMistakeReview: Bool {
        currentPhase == .matchMistakeReview
    }

    var currentMatchData: MatchStageData? {
        switch currentPhase {
        case .match:
            return currentEtap?.matchData
        case .matchMistakeReview:
            return matchReviewStageData
        case .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview:
            return nil
        }
    }

    var activeQuizQuestion: QuizQuestion? {
        switch currentPhase {
        case .match, .matchMistakeReview, .oddOneOut, .oddOneOutMistakeReview:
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

    var activeOddOneOutQuestion: OddOneOutQuestion? {
        switch currentPhase {
        case .match, .matchMistakeReview, .quiz, .quizMistakeReview:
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

    var assistantContextKey: AssistantContextKey {
        if isLevelComplete {
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                isLevelComplete: true,
                stageID: nil,
                visibleTileIDs: []
            )
        }

        switch currentPhase {
        case .match, .matchMistakeReview:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                isLevelComplete: false,
                stageID: currentMatchData?.id,
                visibleTileIDs: activeMatchTiles.map(\.id)
            )
        case .quiz, .quizMistakeReview:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                isLevelComplete: false,
                stageID: activeQuizQuestion?.id,
                visibleTileIDs: []
            )
        case .oddOneOut, .oddOneOutMistakeReview:
            return AssistantContextKey(
                sessionID: sessionID,
                etapIndex: currentEtapIndex,
                phase: currentPhase,
                isLevelComplete: false,
                stageID: activeOddOneOutQuestion?.id,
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
        case .match, .matchMistakeReview, .quiz, .oddOneOut:
            return nil
        }
    }

    var remainingReviewWordCount: Int {
        switch currentPhase {
        case .oddOneOutMistakeReview:
            oddOneOutReviewItems.filter { !$0.isMastered }.count
        default:
            mistakeReviewItems.filter { !$0.isMastered }.count
        }
    }

    var totalReviewWordCount: Int {
        switch currentPhase {
        case .oddOneOutMistakeReview:
            oddOneOutReviewItems.count
        default:
            mistakeReviewItems.count
        }
    }

    var etapLabel: String {
        guard !etaps.isEmpty else { return "" }
        let current = min(currentEtapIndex + 1, etaps.count)
        return "Etap \(current)/\(etaps.count)"
    }

    var progressFraction: Double {
        guard totalSteps > 0 else { return 0 }
        return min(1, Double(completedSteps) / Double(totalSteps))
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
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        completedMatchPairKeysInRound = []
        matchReviewStageData = nil
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        hasPendingQuizAdvance = false
        resetOddOneOutState()

        completedSteps = 0
        totalSteps = max(1, etaps.reduce(0) { $0 + $1.baseStepCount })
        streak = 0
        maxStreak = 0
        mistakes = 0
        isLevelComplete = false

        prepareCurrentEtap()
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
            // If two visible tiles share the exact same term (only possible in the end-of-queue
            // fallback when e.g. (a, c) and (b, c) are on screen together), switch selection to
            // the tapped copy rather than self-matching identical words or penalizing the user.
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
        case .match, .matchMistakeReview, .oddOneOut, .oddOneOutMistakeReview:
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
        case .match, .matchMistakeReview, .oddOneOut, .oddOneOutMistakeReview:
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
        case .match, .matchMistakeReview, .quiz, .quizMistakeReview:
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
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        completedMatchPairKeysInRound = []
        matchReviewStageData = nil
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        hasPendingQuizAdvance = false
        resetOddOneOutState()

        totalSteps = max(1, etaps.reduce(0) { $0 + $1.baseStepCount })
        let priorEtapSteps = etaps[..<currentEtapIndex].reduce(0) { $0 + $1.baseStepCount }
        completedSteps = min(totalSteps, priorEtapSteps)
        mistakes = max(0, checkpoint.mistakes)
        maxStreak = max(0, checkpoint.maxStreak)
        streak = max(0, checkpoint.streak)
        isLevelComplete = false

        prepareCurrentEtap()
        return true
    }

    // MARK: - Match Handlers

    private func handleCorrectMatch(firstTile: MatchTile, secondTile: MatchTile) {
        let groupID = firstTile.groupID
        let removedIDs: Set<UUID> = [firstTile.id, secondTile.id]
        activeMatchTiles.removeAll { removedIDs.contains($0.id) }
        selectedTile = nil
        wrongTileIDs = []

        let matchedKey = MatchPair.makePairKey(
            groupID: groupID,
            first: firstTile.term,
            second: secondTile.term
        )
        completedMatchPairKeysInRound.insert(matchedKey)
        repairActiveTilesInvariantIfNeeded(for: groupID)

        switch currentPhase {
        case .match:
            matchedPairsInEtap += 1
            registerSuccess(incrementCompletedSteps: true)
        case .matchMistakeReview:
            matchedPairsInEtap += 1
            let isCleanMatch = !mistakeTileIDsInCurrentRound.contains(firstTile.id)
                && !mistakeTileIDsInCurrentRound.contains(secondTile.id)
            registerSuccess(incrementCompletedSteps: false, incrementStreak: isCleanMatch)
        case .quiz, .quizMistakeReview, .oddOneOut, .oddOneOutMistakeReview:
            return
        }

        refillActivePairs(shuffleAll: false)
        matchLayoutRevision += 1

        if activeMatchTiles.isEmpty && remainingMatchPairs.isEmpty {
            if !matchMistakePairs.isEmpty {
                schedulePhaseAdvanceToMatchMistakeReview()
            } else {
                schedulePhaseAdvanceToQuiz()
            }
        }
    }

    /// Ensures that when multiple pairs of the same multi-synonym group overlap on the board
    /// (for example `(a, c)` and `(b, c)`) and the user matches across pairs (`a` + `b`),
    /// the remaining tiles of that group can still be paired as distinct synonyms rather than `[c, c]`.
    private func repairActiveTilesInvariantIfNeeded(for groupID: String) {
        let groupIndices = activeMatchTiles.indices.filter { activeMatchTiles[$0].groupID == groupID }
        let remainingPairCount = groupIndices.count / 2
        guard remainingPairCount > 0,
              let group = library.group(withID: groupID),
              group.terms.count >= 2 else {
            return
        }

        var indicesByTermID: [String: [Int]] = [:]
        for idx in groupIndices {
            indicesByTermID[activeMatchTiles[idx].term.id, default: []].append(idx)
        }

        while let (excessTermID, excessIndices) = indicesByTermID.first(where: { $0.value.count > remainingPairCount }),
              let replaceTileIndex = excessIndices.last {
            let excessTerm = activeMatchTiles[replaceTileIndex].term
            let eligibleTerms = group.terms.filter { term in
                term.id != excessTermID && (indicesByTermID[term.id]?.count ?? 0) < remainingPairCount
            }
            guard !eligibleTerms.isEmpty else { break }

            let uncompletedTerms = eligibleTerms.filter { candidate in
                let candidateKey = MatchPair.makePairKey(groupID: groupID, first: excessTerm, second: candidate)
                return !completedMatchPairKeysInRound.contains(candidateKey)
            }
            let sourcePool = uncompletedTerms.isEmpty ? eligibleTerms : uncompletedTerms
            let minCount = sourcePool.map { indicesByTermID[$0.id]?.count ?? 0 }.min() ?? 0
            let leastUsedPool = sourcePool.filter { (indicesByTermID[$0.id]?.count ?? 0) == minCount }
            guard let replacementTerm = leastUsedPool.randomElement() else { break }

            let oldTileID = activeMatchTiles[replaceTileIndex].id
            let wasDirty = mistakeTileIDsInCurrentRound.remove(oldTileID) != nil
            let replacementTile = MatchTile(
                groupID: groupID,
                term: replacementTerm,
                partnerTerm: excessTerm
            )
            activeMatchTiles[replaceTileIndex] = replacementTile
            if wasDirty {
                mistakeTileIDsInCurrentRound.insert(replacementTile.id)
            }

            indicesByTermID[excessTermID]?.removeLast()
            indicesByTermID[replacementTerm.id, default: []].append(replaceTileIndex)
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

    // MARK: - Etap Lifecycle & Stage-Local Mistake Reviews

    private func prepareCurrentEtap() {
        cancelPendingTasks()

        selectedTile = nil
        wrongTileIDs = []
        currentQuestionIndex = 0
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        completedMatchPairKeysInRound = []
        matchReviewStageData = nil
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        resetOddOneOutState()

        guard etaps.indices.contains(currentEtapIndex) else {
            finishLevel()
            return
        }

        let existingEtap = etaps[currentEtapIndex]
        let freshMatchStage = makeMatchStage(from: existingEtap.groups)
        let etap = LevelEtap(
            number: existingEtap.number,
            groups: existingEtap.groups,
            matchData: freshMatchStage,
            quizQuestionCount: existingEtap.quizQuestionCount,
            oddOneOutQuestionCount: existingEtap.oddOneOutQuestionCount
        )
        etaps[currentEtapIndex] = etap

        if !etap.matchData.pairs.isEmpty {
            currentPhase = .match
            currentEtapQuizQuestions = []
            remainingMatchPairs = etap.matchData.pairs
            activeMatchTiles = []
            matchedPairsInEtap = 0
            totalPairsInEtap = etap.matchData.pairs.count
            refillActivePairs(shuffleAll: true)
            matchLayoutRevision += 1
        } else if etap.quizQuestionCount > 0 {
            enterQuizPhase()
        } else if etap.oddOneOutQuestionCount > 0 {
            enterOddOneOutPhase()
        } else {
            completeCurrentEtap()
        }
    }

    private func enterMatchMistakeReviewPhase() {
        wrongResetTask?.cancel()
        selectedTile = nil
        wrongTileIDs = []

        let reviewSeeds = Array(matchMistakePairs.values)
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        completedMatchPairKeysInRound = []

        let reviewPairs = reviewSeeds.map { seed in
            makeMatchPair(group: seed.group, firstTerm: seed.firstTerm, secondTerm: seed.secondTerm)
        }.shuffled()

        guard !reviewPairs.isEmpty else {
            enterQuizPhase()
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
        matchMistakePairs = [:]
        mistakeTileIDsInCurrentRound = []
        completedMatchPairKeysInRound = []
        matchReviewStageData = nil
        activeMatchTiles = []
        remainingMatchPairs = []
        matchedPairsInEtap = 0
        totalPairsInEtap = 0
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        quizMistakePairs = [:]
        currentQuestionIndex = 0

        guard let etap = currentEtap, etap.quizQuestionCount > 0 else {
            currentEtapQuizQuestions = []
            enterOddOneOutPhase()
            return
        }

        let builtQuestions = orderQuizQuestions(buildQuizQuestions(from: etap.groups.shuffled()))
        guard !builtQuestions.isEmpty else {
            currentEtapQuizQuestions = []
            enterOddOneOutPhase()
            return
        }

        currentEtapQuizQuestions = builtQuestions
        currentPhase = .quiz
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
                preferredInitialPromptID: seed.preferredPromptID,
                requiredCleanHits: quizReviewMasteryHits,
                cleanHits: 0,
                lastPromptID: nil
            )
        }
        quizMistakePairs = [:]

        guard !items.isEmpty else {
            enterOddOneOutPhase()
            return
        }

        mistakeReviewItems = items.shuffled()
        currentPhase = .quizMistakeReview
        pickNextReviewQuestion()
    }

    private func pickNextReviewQuestion() {
        let unmastered = mistakeReviewItems.filter { !$0.isMastered }
        guard !unmastered.isEmpty else {
            enterOddOneOutPhase()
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

        guard let chosen = pool.randomElement(),
              let itemIndex = mistakeReviewItems.firstIndex(where: { $0.id == chosen.id }) else {
            enterOddOneOutPhase()
            return
        }

        let pairTerms = [chosen.firstTerm, chosen.secondTerm]
        let prompt: SynonymTerm
        if chosen.lastPromptID == nil,
           let preferredID = chosen.preferredInitialPromptID,
           let preferred = pairTerms.first(where: { $0.id == preferredID }) {
            prompt = preferred
        } else if let alternate = pairTerms.first(where: { $0.id != chosen.lastPromptID }) {
            prompt = alternate
        } else {
            prompt = pairTerms.randomElement() ?? chosen.firstTerm
        }
        let answer = prompt.id == chosen.firstTerm.id ? chosen.secondTerm : chosen.firstTerm

        mistakeReviewItems[itemIndex].lastPromptID = prompt.id
        lastReviewedItemID = chosen.id
        lastReviewedGroupID = chosen.group.id
        currentReviewItemID = chosen.id
        currentReviewQuestion = makeQuizQuestion(group: chosen.group, prompt: prompt, answer: answer)
    }

    private func enterOddOneOutPhase() {
        transitionTask?.cancel()
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        hasPendingQuizAdvance = false
        currentEtapQuizQuestions = []
        quizMistakePairs = [:]
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedItemID = nil
        lastReviewedGroupID = nil
        resetOddOneOutState()

        guard let etap = currentEtap, etap.oddOneOutQuestionCount > 0 else {
            completeCurrentEtap()
            return
        }

        let builtQuestions = orderOddOneOutQuestions(buildOddOneOutQuestions(from: etap.groups.shuffled()))
        guard !builtQuestions.isEmpty else {
            completeCurrentEtap()
            return
        }

        currentEtapOddOneOutQuestions = builtQuestions
        currentOddOneOutIndex = 0
        currentPhase = .oddOneOut
    }

    private func enterOddOneOutMistakeReviewOrCompleteEtap() {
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
                preferredInitialPromptID: nil,
                requiredCleanHits: oddOneOutReviewMasteryHits,
                cleanHits: 0,
                lastPromptID: nil
            )
        }
        oddOneOutMistakePairs = [:]

        guard !items.isEmpty else {
            completeCurrentEtap()
            return
        }

        oddOneOutReviewItems = items.shuffled()
        currentPhase = .oddOneOutMistakeReview
        pickNextOddOneOutReviewQuestion()
    }

    private func pickNextOddOneOutReviewQuestion() {
        let etapPool = currentEtap.map { makeTermPool(from: $0.groups) } ?? []

        while true {
            let unmastered = oddOneOutReviewItems.filter { !$0.isMastered }
            guard !unmastered.isEmpty else {
                completeCurrentEtap()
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
                completeCurrentEtap()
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

    private func completeCurrentEtap() {
        cancelPendingTasks()

        let finishedEtapNumber = currentEtapIndex + 1
        if currentEtapIndex + 1 < etaps.count {
            let checkpoint = LevelCheckpoint(
                levelNumber: level.number,
                roundGroupIDs: etaps.map { $0.groups.map(\.id) },
                completedEtapCount: finishedEtapNumber,
                levelMistakeGroupIDs: [],
                completedSteps: completedSteps,
                mistakes: mistakes,
                maxStreak: maxStreak,
                streak: streak
            )
            onSaveCheckpoint(checkpoint)

            popCallout = "ETAP \(finishedEtapNumber) KAYDEDİLDİ!"
            popCalloutID += 1

            currentEtapIndex += 1
            prepareCurrentEtap()
        } else {
            finishLevel()
        }
    }

    private func finishLevel() {
        cancelPendingTasks()
        currentEtapQuizQuestions = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        matchReviewStageData = nil
        hasPendingQuizAdvance = false
        resetOddOneOutState()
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

        if !conflictFreeIndices.isEmpty {
            // Prioritize groups or polysemous conflict families with >1 remaining queued pair
            // so e.g. (a, b), (b, c), (a, c) come out sequentially across the etap instead of
            // bunching up together when the queue runs out of other words.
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

        // End-of-queue fallback: when no other non-conflicting words remain, still emit the pair,
        // preferring pairs with fewer terms already visible on the board.
        var visibleTermIDs: Set<String> = []
        for tile in activeMatchTiles {
            visibleTermIDs.insert(tile.term.id)
        }
        for tile in pendingAdditions {
            visibleTermIDs.insert(tile.term.id)
        }

        var bestFallbackIndex = remainingMatchPairs.startIndex
        var bestDuplicateScore = Int.max
        for idx in remainingMatchPairs.indices {
            let pair = remainingMatchPairs[idx]
            let duplicates = (visibleTermIDs.contains(pair.first.term.id) ? 1 : 0)
                + (visibleTermIDs.contains(pair.second.term.id) ? 1 : 0)
            if duplicates < bestDuplicateScore {
                bestDuplicateScore = duplicates
                bestFallbackIndex = idx
                if duplicates == 0 { break }
            }
        }

        return remainingMatchPairs.remove(at: bestFallbackIndex)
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
        shakeTrigger += 1
    }

    private func scheduleWrongTileReset() {
        wrongResetTask?.cancel()
        wrongResetTask = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            wrongTileIDs = []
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

    private func schedulePhaseAdvanceToQuiz(delayMilliseconds: Int = 180) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, currentPhase.isMatchStage else { return }
            enterQuizPhase()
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
            enterOddOneOutMistakeReviewOrCompleteEtap()
        }
    }

    private func advanceReviewOddOneOutNow() {
        guard currentPhase == .oddOneOutMistakeReview else { return }
        oddOneOutResolvedOddID = nil
        oddOneOutWrongCardIDs = []
        pickNextOddOneOutReviewQuestion()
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

    func cancelPendingTasks() {
        transitionTask?.cancel()
        wrongResetTask?.cancel()
    }

    // MARK: - Etap, Match & Quiz Generation

    private func buildEtaps(from rounds: [[SynonymGroup]]) -> [LevelEtap] {
        rounds.enumerated().compactMap { index, chunk in
            guard !chunk.isEmpty else { return nil }
            let matchStage = makeMatchStage(from: chunk)
            let quizCount = chunk.reduce(0) { $0 + $1.pairCombinationCount }
            let oddOneOutCount = chunk.reduce(0) { acc, group in
                acc + (hasNonConflictingOddCandidate(for: group) ? group.pairCombinationCount : 0)
            }
            return LevelEtap(
                number: index + 1,
                groups: chunk,
                matchData: matchStage,
                quizQuestionCount: quizCount,
                oddOneOutQuestionCount: oddOneOutCount
            )
        }
    }

    private func makeMatchStage(from groups: [SynonymGroup]) -> MatchStageData {
        let pairs = groups.shuffled().flatMap { makeMatchPairs(from: $0) }.shuffled()
        return MatchStageData(pairs: pairs)
    }

    private func makeMatchPairs(from group: SynonymGroup) -> [MatchPair] {
        let shuffledTerms = group.terms.shuffled()
        guard shuffledTerms.count >= 2 else { return [] }

        var pairs: [MatchPair] = []
        pairs.reserveCapacity(group.pairCombinationCount)

        for i in 0..<(shuffledTerms.count - 1) {
            for j in (i + 1)..<shuffledTerms.count {
                pairs.append(
                    makeMatchPair(
                        group: group,
                        firstTerm: shuffledTerms[i],
                        secondTerm: shuffledTerms[j]
                    )
                )
            }
        }

        return pairs.shuffled()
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

    private func buildQuizQuestions(from groups: [SynonymGroup]) -> [QuizQuestion] {
        var questions: [QuizQuestion] = []

        for group in groups {
            let shuffledTerms = group.terms.shuffled()
            let count = shuffledTerms.count
            guard count >= 2 else { continue }

            for i in 0..<(count - 1) {
                for j in (i + 1)..<count {
                    let distance = j - i
                    let askIFirst = (2 * distance < count) || (2 * distance == count && i < count / 2)
                    let prompt = askIFirst ? shuffledTerms[i] : shuffledTerms[j]
                    let answer = askIFirst ? shuffledTerms[j] : shuffledTerms[i]
                    questions.append(makeQuizQuestion(group: group, prompt: prompt, answer: answer))
                }
            }
        }

        return questions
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

    private func makeQuizQuestion(group: SynonymGroup, prompt: SynonymTerm, answer: SynonymTerm) -> QuizQuestion {
        var options: [SynonymTerm] = [answer]
        var seenWords: Set<String> = [answer.normalizedWord, prompt.normalizedWord]

        func appendRandomDistractors(from pool: [(groupID: String, term: SynonymTerm)]) {
            guard !pool.isEmpty, options.count < 4 else { return }
            let maxAttempts = min(pool.count * 2, 48)
            for _ in 0..<maxAttempts {
                guard options.count < 4 else { return }
                let entry = pool[Int.random(in: 0..<pool.count)]
                guard entry.groupID != group.id else { continue }
                let candidate = entry.term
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

        appendRandomDistractors(from: levelTermPool)
        if options.count < 4 {
            appendRandomDistractors(from: globalTermPool)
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

    private func buildOddOneOutQuestions(from groups: [SynonymGroup]) -> [OddOneOutQuestion] {
        let etapPool = makeTermPool(from: groups)
        var intruderUsageCounts: [String: Int] = [:]
        var questions: [OddOneOutQuestion] = []

        for group in groups {
            let shuffledTerms = group.terms.shuffled()
            let count = shuffledTerms.count
            guard count >= 2 else { continue }

            for i in 0..<(count - 1) {
                for j in (i + 1)..<count {
                    if let question = makeOddOneOutQuestion(
                        group: group,
                        first: shuffledTerms[i],
                        second: shuffledTerms[j],
                        etapPool: etapPool,
                        intruderUsageCounts: &intruderUsageCounts
                    ) {
                        questions.append(question)
                    }
                }
            }
        }

        return questions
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
}
