import Foundation
import Observation

@Observable
@MainActor
final class LevelSessionModel {
    let level: GameLevel
    private let library: WordLibrary
    private let onSaveCheckpoint: (LevelCheckpoint) -> Void

    private let targetVisiblePairs = 7
    private let quizReviewMasteryHits = 1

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
    private(set) var hasPendingMatchPhaseAdvance = false

    private var matchReviewStageData: MatchStageData?
    private var activeMatchPairsByGroupID: [String: MatchPair] = [:]
    private var remainingMatchPairs: [MatchPair] = []
    private var matchMistakeGroupIDs: Set<String> = []

    // Quiz state
    private(set) var currentEtapQuizQuestions: [QuizQuestion] = []
    private(set) var currentQuestionIndex = 0
    private(set) var selectedWrongOptionIDs: Set<String> = []
    private(set) var selectedCorrectOptionID: String?

    @ObservationIgnored
    private lazy var levelTermPool: [(groupID: String, term: SynonymTerm)] = level.groups.flatMap { group in
        group.terms.map { (group.id, $0) }
    }
    @ObservationIgnored
    private lazy var globalTermPool: [(groupID: String, term: SynonymTerm)] = library.groups.flatMap { group in
        group.terms.map { (group.id, $0) }
    }

    // Stage-local Quiz mistake review state
    private var quizMistakeGroupIDs: Set<String> = []
    private(set) var mistakeReviewItems: [MistakeReviewItem] = []
    private(set) var currentReviewQuestion: QuizQuestion?
    private(set) var currentReviewItemID: String?
    private var lastReviewedGroupID: String?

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
        case .quiz, .quizMistakeReview:
            return nil
        }
    }

    var activeQuizQuestion: QuizQuestion? {
        switch currentPhase {
        case .match, .matchMistakeReview:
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
        }
    }

    var currentReviewItem: MistakeReviewItem? {
        guard currentPhase == .quizMistakeReview, let id = currentReviewItemID else { return nil }
        return mistakeReviewItems.first { $0.id == id }
    }

    var remainingReviewWordCount: Int {
        mistakeReviewItems.filter { !$0.isMastered }.count
    }

    var totalReviewWordCount: Int {
        mistakeReviewItems.count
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
        matchMistakeGroupIDs = []
        hasPendingMatchPhaseAdvance = false
        matchReviewStageData = nil
        quizMistakeGroupIDs = []
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedGroupID = nil

        completedSteps = 0
        totalSteps = max(1, etaps.reduce(0) { $0 + $1.baseStepCount })
        streak = 0
        maxStreak = 0
        mistakes = 0
        isLevelComplete = false

        prepareCurrentEtap()
    }

    @discardableResult
    func tapMatchTile(_ tile: MatchTile, deferPhaseAdvance: Bool = false) -> MatchTileTapOutcome {
        guard currentPhase.isMatchStage,
              currentMatchData != nil,
              !hasPendingMatchPhaseAdvance,
              activeMatchTiles.contains(where: { $0.id == tile.id }) else {
            return .ignored
        }

        guard let currentSelection = selectedTile else {
            wrongTileIDs = []
            selectedTile = tile
            return .selected(tile)
        }

        if currentSelection.id == tile.id {
            selectedTile = nil
            return .deselected(tile)
        }

        if currentSelection.groupID == tile.groupID {
            handleCorrectMatch(groupID: tile.groupID, deferPhaseAdvance: deferPhaseAdvance)
            return .matched(tile)
        } else {
            selectedTile = nil
            wrongTileIDs = [currentSelection.id, tile.id]
            recordMatchMistakeGroup(currentSelection.groupID)
            recordMatchMistakeGroup(tile.groupID)
            registerMistake()
            scheduleWrongTileReset()
            return .mismatched(tile)
        }
    }

    func completePendingMatchPhaseAdvance() {
        transitionTask?.cancel()
        guard currentPhase.isMatchStage,
              hasPendingMatchPhaseAdvance,
              activeMatchTiles.isEmpty,
              remainingMatchPairs.isEmpty else {
            return
        }

        hasPendingMatchPhaseAdvance = false
        if !matchMistakeGroupIDs.isEmpty {
            enterMatchMistakeReviewPhase()
        } else {
            enterQuizPhase()
        }
    }

    func schedulePendingMatchPhaseAdvance(delayMilliseconds: Int) {
        guard currentPhase.isMatchStage,
              hasPendingMatchPhaseAdvance,
              activeMatchTiles.isEmpty,
              remainingMatchPairs.isEmpty else {
            return
        }

        if !matchMistakeGroupIDs.isEmpty {
            schedulePhaseAdvanceToMatchMistakeReview(delayMilliseconds: delayMilliseconds)
        } else {
            schedulePhaseAdvanceToQuiz(delayMilliseconds: delayMilliseconds)
        }
    }

    @discardableResult
    func selectQuizOption(_ option: SynonymTerm, deferAdvance: Bool = false) -> QuizSelectionOutcome {
        switch currentPhase {
        case .quiz:
            return handleStandardQuizSelection(option, deferAdvance: deferAdvance)
        case .quizMistakeReview:
            return handleMistakeReviewSelection(option, deferAdvance: deferAdvance)
        case .match, .matchMistakeReview:
            return .ignored
        }
    }

    func completePendingQuizAdvance() {
        transitionTask?.cancel()
        guard selectedCorrectOptionID != nil else { return }

        switch currentPhase {
        case .quiz:
            advanceStandardQuizNow()
        case .quizMistakeReview:
            advanceReviewQuizNow()
        case .match, .matchMistakeReview:
            return
        }
    }

    func schedulePendingQuizAdvance(delayMilliseconds: Int) {
        guard selectedCorrectOptionID != nil else { return }

        switch currentPhase {
        case .quiz:
            scheduleQuizAdvance(delayMilliseconds: delayMilliseconds)
        case .quizMistakeReview:
            scheduleReviewAdvance(delayMilliseconds: delayMilliseconds)
        case .match, .matchMistakeReview:
            return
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
        matchMistakeGroupIDs = []
        hasPendingMatchPhaseAdvance = false
        matchReviewStageData = nil
        quizMistakeGroupIDs = []
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedGroupID = nil

        totalSteps = max(1, etaps.reduce(0) { $0 + $1.baseStepCount })
        let priorEtapSteps = etaps[..<currentEtapIndex].reduce(0) { $0 + $1.baseStepCount }
        completedSteps = max(priorEtapSteps, min(totalSteps, checkpoint.completedSteps))
        mistakes = max(0, checkpoint.mistakes)
        maxStreak = max(0, checkpoint.maxStreak)
        streak = max(0, checkpoint.streak)
        isLevelComplete = false

        prepareCurrentEtap()
        return true
    }

    // MARK: - Match Handlers

    private func handleCorrectMatch(groupID: String, deferPhaseAdvance: Bool) {
        activeMatchTiles.removeAll { $0.groupID == groupID }
        activeMatchPairsByGroupID.removeValue(forKey: groupID)
        selectedTile = nil
        wrongTileIDs = []

        switch currentPhase {
        case .match:
            matchedPairsInEtap += 1
            registerSuccess(incrementCompletedSteps: true)
        case .matchMistakeReview:
            matchedPairsInEtap += 1
            let isCleanMatch = !matchMistakeGroupIDs.contains(groupID)
            registerSuccess(incrementCompletedSteps: false, incrementStreak: isCleanMatch)
        case .quiz, .quizMistakeReview:
            return
        }

        refillActivePairs(shuffleAll: false)
        matchLayoutRevision += 1

        if activeMatchTiles.isEmpty && remainingMatchPairs.isEmpty {
            if deferPhaseAdvance {
                hasPendingMatchPhaseAdvance = true
            } else if !matchMistakeGroupIDs.isEmpty {
                schedulePhaseAdvanceToMatchMistakeReview()
            } else {
                schedulePhaseAdvanceToQuiz()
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
            registerSuccess(incrementCompletedSteps: true, incrementStreak: cleanHit)
            if !deferAdvance {
                scheduleQuizAdvance(delayMilliseconds: cleanHit ? 240 : 300)
            }
            return .correct(option)
        } else {
            selectedWrongOptionIDs.insert(option.id)
            recordQuizMistakeGroup(question.groupID)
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

            if cleanHit {
                mistakeReviewItems[itemIndex].cleanHits += 1
                registerSuccess(incrementCompletedSteps: false, incrementStreak: true)
            }

            if !deferAdvance {
                scheduleReviewAdvance(delayMilliseconds: cleanHit ? 200 : 280)
            }
            return .correct(option)
        } else {
            selectedWrongOptionIDs.insert(option.id)
            mistakeReviewItems[itemIndex].cleanHits = 0
            mistakeReviewItems[itemIndex].requiredCleanHits = quizReviewMasteryHits
            registerMistake()
            return .wrong(option)
        }
    }

    private func recordMatchMistakeGroup(_ groupID: String) {
        guard library.group(withID: groupID) != nil else { return }
        matchMistakeGroupIDs.insert(groupID)
    }

    private func recordQuizMistakeGroup(_ groupID: String) {
        guard library.group(withID: groupID) != nil else { return }
        quizMistakeGroupIDs.insert(groupID)
    }

    // MARK: - Etap Lifecycle & Stage-Local Mistake Reviews

    private func prepareCurrentEtap() {
        cancelPendingTasks()

        selectedTile = nil
        wrongTileIDs = []
        currentQuestionIndex = 0
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        matchMistakeGroupIDs = []
        hasPendingMatchPhaseAdvance = false
        matchReviewStageData = nil
        quizMistakeGroupIDs = []
        mistakeReviewItems = []
        currentReviewQuestion = nil
        currentReviewItemID = nil
        lastReviewedGroupID = nil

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
            quizQuestionCount: existingEtap.quizQuestionCount
        )
        etaps[currentEtapIndex] = etap

        if !etap.matchData.pairs.isEmpty {
            currentPhase = .match
            currentEtapQuizQuestions = []
            remainingMatchPairs = etap.matchData.pairs
            activeMatchPairsByGroupID = [:]
            activeMatchTiles = []
            matchedPairsInEtap = 0
            totalPairsInEtap = etap.matchData.pairs.count
            refillActivePairs(shuffleAll: true)
            matchLayoutRevision += 1
        } else if etap.quizQuestionCount > 0 {
            enterQuizPhase()
        } else {
            completeCurrentEtap()
        }
    }

    private func enterMatchMistakeReviewPhase() {
        wrongResetTask?.cancel()
        selectedTile = nil
        wrongTileIDs = []
        hasPendingMatchPhaseAdvance = false

        let reviewGroups = matchMistakeGroupIDs.compactMap { library.group(withID: $0) }
        matchMistakeGroupIDs = []

        let reviewPairs = reviewGroups.compactMap { makeMatchPair(from: $0) }.shuffled()
        guard !reviewPairs.isEmpty else {
            enterQuizPhase()
            return
        }

        matchReviewStageData = MatchStageData(pairs: reviewPairs)
        currentPhase = .matchMistakeReview
        remainingMatchPairs = reviewPairs
        activeMatchPairsByGroupID = [:]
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
        matchMistakeGroupIDs = []
        hasPendingMatchPhaseAdvance = false
        matchReviewStageData = nil
        activeMatchPairsByGroupID = [:]
        activeMatchTiles = []
        remainingMatchPairs = []
        matchedPairsInEtap = 0
        totalPairsInEtap = 0
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        quizMistakeGroupIDs = []
        currentQuestionIndex = 0

        guard let etap = currentEtap, etap.quizQuestionCount > 0 else {
            currentEtapQuizQuestions = []
            completeCurrentEtap()
            return
        }

        let builtQuestions = buildQuizQuestions(from: etap.groups.shuffled()).shuffled()
        guard !builtQuestions.isEmpty else {
            currentEtapQuizQuestions = []
            completeCurrentEtap()
            return
        }

        currentEtapQuizQuestions = builtQuestions
        currentPhase = .quiz
    }

    private func enterQuizMistakeReviewOrCompleteEtap() {
        selectedWrongOptionIDs = []
        selectedCorrectOptionID = nil
        lastReviewedGroupID = nil

        let items = quizMistakeGroupIDs.compactMap { groupID -> MistakeReviewItem? in
            guard let group = library.group(withID: groupID) else { return nil }
            return MistakeReviewItem(
                group: group,
                requiredCleanHits: quizReviewMasteryHits,
                cleanHits: 0,
                lastPromptID: nil
            )
        }
        quizMistakeGroupIDs = []

        guard !items.isEmpty else {
            completeCurrentEtap()
            return
        }

        mistakeReviewItems = items.shuffled()
        currentPhase = .quizMistakeReview
        pickNextReviewQuestion()
    }

    private func pickNextReviewQuestion() {
        let unmastered = mistakeReviewItems.filter { !$0.isMastered }
        guard !unmastered.isEmpty else {
            completeCurrentEtap()
            return
        }

        let nonRepeating = unmastered.filter { $0.id != lastReviewedGroupID }
        let pool = nonRepeating.isEmpty ? unmastered : nonRepeating

        guard let chosen = pool.randomElement(),
              let itemIndex = mistakeReviewItems.firstIndex(where: { $0.id == chosen.id }) else {
            completeCurrentEtap()
            return
        }

        let group = chosen.group
        let alternatePrompts = group.terms.filter { $0.id != chosen.lastPromptID }
        let prompt = (alternatePrompts.isEmpty ? group.terms : alternatePrompts).randomElement() ?? group.terms[0]
        let validAnswers = group.terms.filter { $0.id != prompt.id }
        let answer = validAnswers.randomElement() ?? group.terms.last ?? prompt

        mistakeReviewItems[itemIndex].lastPromptID = prompt.id
        lastReviewedGroupID = chosen.id
        currentReviewItemID = chosen.id
        currentReviewQuestion = makeQuizQuestion(group: group, prompt: prompt, answer: answer)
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
        isLevelComplete = true
        popBurstTrigger += 1
    }

    // MARK: - Match Streaming Refill

    private func refillActivePairs(shuffleAll: Bool) {
        guard currentPhase.isMatchStage else { return }

        var newlyAdded: [MatchTile] = []

        while activeMatchPairsByGroupID.count < targetVisiblePairs,
              let nextPair = popNextConflictFreePair() {
            activeMatchPairsByGroupID[nextPair.id] = nextPair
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

    private func popNextConflictFreePair() -> MatchPair? {
        guard !remainingMatchPairs.isEmpty else { return nil }

        let activeGroups = activeMatchPairsByGroupID.values.map(\.group)
        if let index = remainingMatchPairs.firstIndex(where: { candidate in
            !activeGroups.contains(where: { library.groupsConflict($0, candidate.group) })
        }) {
            return remainingMatchPairs.remove(at: index)
        }

        return remainingMatchPairs.removeFirst()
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
            hasPendingMatchPhaseAdvance = false
            enterMatchMistakeReviewPhase()
        }
    }

    private func schedulePhaseAdvanceToQuiz(delayMilliseconds: Int = 180) {
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled, currentPhase.isMatchStage else { return }
            hasPendingMatchPhaseAdvance = false
            enterQuizPhase()
        }
    }

    private func advanceStandardQuizNow() {
        guard currentPhase == .quiz else { return }
        selectedCorrectOptionID = nil
        selectedWrongOptionIDs = []

        if currentQuestionIndex + 1 < currentEtapQuizQuestions.count {
            currentQuestionIndex += 1
        } else {
            enterQuizMistakeReviewOrCompleteEtap()
        }
    }

    private func advanceReviewQuizNow() {
        guard currentPhase == .quizMistakeReview else { return }
        selectedCorrectOptionID = nil
        selectedWrongOptionIDs = []
        pickNextReviewQuestion()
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

    func cancelPendingTasks() {
        transitionTask?.cancel()
        wrongResetTask?.cancel()
    }

    // MARK: - Etap Generation

    private func buildEtaps(from rounds: [[SynonymGroup]]) -> [LevelEtap] {
        rounds.enumerated().compactMap { index, chunk in
            guard !chunk.isEmpty else { return nil }
            let matchStage = makeMatchStage(from: chunk)
            let quizCount = chunk.reduce(0) { count, group in
                guard group.terms.count >= 2 else { return count }
                return count + (group.terms.count == 2 ? 1 : group.terms.count)
            }
            return LevelEtap(
                number: index + 1,
                groups: chunk,
                matchData: matchStage,
                quizQuestionCount: quizCount
            )
        }
    }

    private func makeMatchStage(from groups: [SynonymGroup]) -> MatchStageData {
        let pairs = groups.shuffled().compactMap { makeMatchPair(from: $0) }
        return MatchStageData(pairs: pairs)
    }

    private func makeMatchPair(from group: SynonymGroup) -> MatchPair? {
        let picked = Array(group.terms.shuffled().prefix(2))
        guard picked.count == 2 else { return nil }
        return MatchPair(
            group: group,
            first: MatchTile(groupID: group.id, term: picked[0]),
            second: MatchTile(groupID: group.id, term: picked[1])
        )
    }

    private func buildQuizQuestions(from groups: [SynonymGroup]) -> [QuizQuestion] {
        var questions: [QuizQuestion] = []

        for group in groups {
            guard group.terms.count >= 2 else { continue }

            if group.terms.count == 2 {
                let askFirst = Bool.random()
                let prompt = askFirst ? group.terms[0] : group.terms[1]
                let answer = askFirst ? group.terms[1] : group.terms[0]
                questions.append(makeQuizQuestion(group: group, prompt: prompt, answer: answer))
            } else {
                for prompt in group.terms {
                    let validAnswers = group.terms.filter { $0.id != prompt.id }
                    guard let chosenAnswer = validAnswers.randomElement() else { continue }
                    questions.append(makeQuizQuestion(group: group, prompt: prompt, answer: chosenAnswer))
                }
            }
        }

        return questions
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
}
