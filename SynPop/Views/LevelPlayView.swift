import SwiftUI

struct LevelPlayView: View {
    private enum SpeechTaskOwner {
        case flashcard
        case quiz
    }

    let level: GameLevel
    let checkpoint: LevelCheckpoint?
    let library: WordLibrary
    let progress: ProgressStore
    let assistant: WordAssistantModel
    let speaker: WordSpeaker
    let onSelectNextLevel: (GameLevel) -> Void
    let onReplay: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @State private var session: LevelSessionModel
    @State private var isAssistantOpen = false
    @State private var speechTask: Task<Void, Never>?
    @State private var quizAdvanceTask: Task<Void, Never>?
    @State private var activeSpeechTaskID: UUID?
    @State private var speechTaskOwner: SpeechTaskOwner?
    @State private var lastAutoSpokenQuestionID: UUID?
    @State private var lastAutoSpokenFlashcardID: UUID?
    @State private var isPromptSpeaking = false
    @State private var isFlashcardSpeaking = false

    private let autoSpeakDelayMilliseconds = 240
    private let reduceMotionAutoSpeakDelayMilliseconds = 150
    private let flashcardAutoSpeakDelayMilliseconds = 110
    private let reduceMotionFlashcardAutoSpeakDelayMilliseconds = 60
    private let postAnswerSettleMilliseconds = 55

    init(
        level: GameLevel,
        checkpoint: LevelCheckpoint? = nil,
        library: WordLibrary,
        progress: ProgressStore,
        assistant: WordAssistantModel,
        speaker: WordSpeaker? = nil,
        onSelectNextLevel: @escaping (GameLevel) -> Void,
        onReplay: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.level = level
        self.checkpoint = checkpoint
        self.library = library
        self.progress = progress
        self.assistant = assistant
        self.speaker = speaker ?? WordSpeaker()
        self.onSelectNextLevel = onSelectNextLevel
        self.onReplay = onReplay
        self.onClose = onClose
        _session = State(
            initialValue: LevelSessionModel(
                level: level,
                library: library,
                checkpoint: checkpoint,
                onSaveCheckpoint: { saved in
                    progress.saveCheckpoint(saved)
                },
                onClearCheckpoint: {
                    progress.clearCheckpoint(for: level.number)
                },
                onAdvanceTheme: {
                    progress.advanceAppTheme()
                }
            )
        )
    }

    private var nextLevel: GameLevel? {
        guard !level.isDaily else { return nil }
        return library.level(numbered: level.number + 1)
    }

    private var activeTheme: LevelTheme {
        progress.activeTheme
    }

    var body: some View {
        AssistantDrawerContainer(
            isOpen: $isAssistantOpen,
            assistant: assistant,
            theme: activeTheme,
            isEdgeOpenEnabled: session.currentPhase != .flashcard,
            onPrepareOpen: prepareAssistantContext,
            onSpeakTerm: speakAssistantTerm,
            onDidClose: resumeAudioFlowIfNeeded
        ) {
            ZStack {
                SynPopBackground(theme: activeTheme)

                VStack(spacing: 6) {
                    VStack(spacing: 6) {
                        HStack(spacing: 10) {
                            Button("Kapat", systemImage: "xmark", action: closeLevel)
                                .labelStyle(.iconOnly)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ForestColor.textPrimary)
                                .frame(width: 36, height: 36)
                                .background(activeTheme.surface(for: colorScheme), in: .circle)
                                .overlay {
                                    Circle()
                                        .strokeBorder(activeTheme.border(for: colorScheme), lineWidth: 1)
                                }
                                .buttonStyle(.plain)

                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(activeTheme.surfaceMuted(for: colorScheme))
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(
                                                activeTheme.primary.opacity(colorScheme == .dark ? 0.34 : 0.24),
                                                lineWidth: 0.9
                                            )
                                    }

                                Capsule()
                                    .fill(activeTheme.gradient)
                                    .scaleEffect(x: max(0.03, session.progressFraction), y: 1, anchor: .leading)
                                    .animation(
                                        reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.38, dampingFraction: 0.78),
                                        value: session.progressFraction
                                    )
                                    .animation(
                                        reduceMotion ? .easeInOut(duration: 0.16) : .easeInOut(duration: 0.32),
                                        value: activeTheme
                                    )
                            }
                            .frame(height: 10)
                            .clipShape(.capsule)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Bölüm ilerlemesi")
                            .accessibilityValue(
                                session.usesFlashcardScreening
                                    ? "%\(Int((session.progressFraction * 100).rounded()))"
                                    : "\(session.completedPhaseCount) / \(max(1, session.totalPhaseCount)) faz"
                            )

                            AssistantButton(theme: activeTheme, action: openAssistant)
                        }

                        if !session.isLevelComplete {
                            HStack(spacing: 8) {
                                HStack(spacing: 8) {
                                    Text(level.title)
                                        .font(.system(.headline, design: .rounded, weight: .black))
                                        .foregroundStyle(ForestColor.textPrimary)
                                        .lineLimit(1)

                                    Text(session.etapLabel)
                                        .font(.system(.caption, design: .rounded, weight: .bold))
                                        .foregroundStyle(activeTheme.primary)
                                        .monospacedDigit()
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(
                                            activeTheme.primary.opacity(colorScheme == .dark ? 0.20 : 0.12),
                                            in: .capsule
                                        )
                                        .overlay {
                                            Capsule()
                                                .strokeBorder(
                                                    activeTheme.primary.opacity(colorScheme == .dark ? 0.42 : 0.30),
                                                    lineWidth: 1
                                                )
                                        }
                                        .animation(
                                            reduceMotion ? .easeInOut(duration: 0.14) : .easeInOut(duration: 0.28),
                                            value: activeTheme
                                        )
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 6)

                                HStack(spacing: 6) {
                                    if let phaseProgress = session.activeGamePhaseProgress,
                                       phaseProgress.totalCount > 1 {
                                        GamePhaseDotsView(
                                            currentIndex: phaseProgress.currentIndex,
                                            totalCount: phaseProgress.totalCount,
                                            theme: activeTheme,
                                            isMistakeReview: session.currentMode == .review
                                        )
                                        .transition(.opacity)
                                    }

                                    HStack(spacing: 5) {
                                        Image(systemName: session.currentMode.systemImage)
                                            .font(.system(size: 12, weight: .bold))
                                        Text(session.currentMode.title)
                                            .font(.system(.caption, design: .rounded, weight: .bold))
                                            .lineLimit(1)
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(modeBadgeGradient, in: .capsule)
                                    .animation(
                                        reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.25),
                                        value: modeBadgeAnimationID
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)

                    ZStack {
                        if session.isLevelComplete {
                            LevelVictoryView(
                                level: level,
                                theme: activeTheme,
                                stars: session.earnedStars,
                                accuracy: session.accuracy,
                                maxStreak: session.maxStreak,
                                mistakes: session.mistakes,
                                knownGroupCount: session.usesFlashcardScreening ? session.levelKnownGroupCount : nil,
                                practicedGroupCount: session.usesFlashcardScreening ? session.levelPracticedGroupCount : nil,
                                nextLevelTitle: nextLevel?.title,
                                onNextLevel: nextLevel.map { target in
                                    { onSelectNextLevel(target) }
                                },
                                onReplay: onReplay,
                                onBackToMap: closeLevel
                            )
                            .padding(.horizontal, 14)
                            .transition(.scale(scale: 0.90).combined(with: .opacity))
                        } else if !session.visibleFlashcards.isEmpty {
                            FlashcardStageView(
                                visibleCards: session.visibleFlashcards,
                                theme: activeTheme,
                                isFlipped: session.isCurrentFlashcardFlipped,
                                isSpeaking: isFlashcardSpeaking,
                                remainingCardCount: session.flashcardRemainingCardCount,
                                unknownGroupCount: session.flashcardUnknownGroupCount,
                                knownGroupCount: session.flashcardConfirmedKnownGroupCount,
                                canUndo: session.canUndoFlashcard,
                                onFlip: session.flipCurrentFlashcard,
                                onSwipe: handleFlashcardSwipe,
                                onUndo: handleFlashcardUndo,
                                onSpeak: speakFlashcardTerm
                            )
                            .padding(.horizontal, 16)
                            .frame(maxWidth: 500, maxHeight: .infinity)
                            .transition(.opacity)
                        } else if session.currentPhase == .flashcardSummary,
                                  let etap = session.currentEtap {
                            FlashcardSummaryView(
                                etapNumber: etap.number,
                                unknownGroups: session.flashcardUnknownGroups,
                                knownGroups: session.flashcardKnownGroups,
                                nextEtapNumber: session.nextEtapNumber,
                                theme: activeTheme,
                                onToggleGroup: session.toggleBasketMembership,
                                onSpeak: speakFlashcardTerm,
                                onContinue: session.startPracticeFromFlashcardSummary
                            )
                            .id(etap.id)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: 500, maxHeight: .infinity)
                            .transition(.opacity)
                        } else if let board = session.currentMatchData {
                            MatchBoardView(
                                boardID: board.id,
                                layoutRevision: session.matchLayoutRevision,
                                tiles: session.activeMatchTiles,
                                matchedCount: session.matchedPairsInEtap,
                                totalPairs: session.totalPairsInEtap,
                                isMistakeReview: session.isMatchMistakeReview,
                                theme: activeTheme,
                                selectedTile: session.selectedTile,
                                wrongTileIDs: session.wrongTileIDs,
                                onTap: handleMatchTileTap
                            )
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(.opacity)
                        } else if let question = session.activeQuizQuestion {
                            VStack(spacing: 10) {
                                if let reviewItem = session.currentReviewItem {
                                    MistakeReviewBannerView(
                                        remainingWords: session.remainingReviewWordCount,
                                        cleanHits: reviewItem.cleanHits,
                                        requiredCleanHits: reviewItem.requiredCleanHits
                                    )
                                }

                                ZStack {
                                    QuizStageView(
                                        question: question,
                                        progressPosition: session.quizProgress,
                                        theme: activeTheme,
                                        selectedCorrectID: session.selectedCorrectOptionID,
                                        selectedWrongIDs: session.selectedWrongOptionIDs,
                                        isSpeaking: isPromptSpeaking,
                                        onSpeak: {
                                            speakQuestionManually(question)
                                        },
                                        onSelect: handleQuizOptionSelection
                                    )
                                    .id(question.id)
                                    .transition(quizQuestionTransition)
                                }
                            }
                            .animation(quizQuestionAnimation, value: question.id)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: 500, maxHeight: .infinity)
                            .transition(.opacity)
                        } else if let oddQuestion = session.activeOddOneOutQuestion {
                            VStack(spacing: 10) {
                                if let reviewItem = session.currentReviewItem {
                                    MistakeReviewBannerView(
                                        remainingWords: session.remainingReviewWordCount,
                                        cleanHits: reviewItem.cleanHits,
                                        requiredCleanHits: reviewItem.requiredCleanHits
                                    )
                                }

                                ZStack {
                                    OddOneOutStageView(
                                        question: oddQuestion,
                                        progressPosition: session.oddOneOutProgress,
                                        theme: activeTheme,
                                        isMistakeReview: session.currentPhase == .oddOneOutMistakeReview,
                                        resolvedOddID: session.oddOneOutResolvedOddID,
                                        wrongCardIDs: session.oddOneOutWrongCardIDs,
                                        onSelect: handleOddOneOutCardTap
                                    )
                                    .id(oddQuestion.id)
                                    .transition(quizQuestionTransition)
                                }
                            }
                            .animation(quizQuestionAnimation, value: oddQuestion.id)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: 500, maxHeight: .infinity)
                            .transition(.opacity)
                        } else if let groupFindQuestion = session.activeGroupFindQuestion {
                            VStack(spacing: 10) {
                                if let reviewItem = session.currentGroupFindReviewItem {
                                    MistakeReviewBannerView(
                                        remainingWords: session.remainingReviewWordCount,
                                        cleanHits: reviewItem.cleanHits,
                                        requiredCleanHits: reviewItem.requiredCleanHits
                                    )
                                }

                                ZStack {
                                    GroupFindStageView(
                                        question: groupFindQuestion,
                                        progressPosition: session.groupFindProgress,
                                        theme: activeTheme,
                                        isMistakeReview: session.currentPhase == .groupFindMistakeReview,
                                        selectedOptionIDs: session.groupFindSelectedOptionIDs,
                                        confirmedCorrectIDs: session.groupFindConfirmedCorrectIDs,
                                        confirmedWrongIDs: session.groupFindConfirmedWrongIDs,
                                        feedback: session.groupFindFeedback,
                                        isResolved: session.groupFindIsResolved,
                                        canSubmit: session.canSubmitGroupFind,
                                        onToggleOption: handleGroupFindOptionTap,
                                        onSubmit: handleGroupFindSubmit
                                    )
                                    .id(groupFindQuestion.id)
                                    .transition(quizQuestionTransition)
                                }
                            }
                            .animation(quizQuestionAnimation, value: groupFindQuestion.id)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: 500, maxHeight: .infinity)
                            .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(reduceMotion ? .easeInOut(duration: 0.16) : .easeInOut(duration: 0.25), value: session.currentEtapIndex)
                    .animation(reduceMotion ? .easeInOut(duration: 0.16) : .easeInOut(duration: 0.24), value: stageTransitionKey)
                    .animation(reduceMotion ? .easeInOut(duration: 0.20) : .spring(response: 0.42, dampingFraction: 0.78), value: session.isLevelComplete)
                }
                .padding(.top, 4)
                .padding(.bottom, 2)
                .frame(maxWidth: 680, maxHeight: .infinity)

                PopBurstView(
                    trigger: session.popBurstTrigger,
                    theme: activeTheme,
                    isCelebration: true
                )
            }
        }
        .onChange(of: session.isLevelComplete, handleLevelCompletion)
        .onChange(of: session.currentFlashcard?.id, initial: true) {
            handleFlashcardChange()
        }
        .onChange(of: session.activeQuizQuestion?.id, initial: true) {
            handleQuizQuestionChange()
        }
        .onChange(of: audioPreheatWords, initial: true) { _, words in
            prepareAudioForActiveBoard(words: words)
        }
        .onChange(of: session.assistantContextKey, initial: true, handleAssistantContextChange)
        .onChange(of: isAssistantOpen) { _, nowOpen in
            if nowOpen {
                if let questionID = session.activeQuizQuestion?.id {
                    lastAutoSpokenQuestionID = questionID
                }
                if let flashcardID = session.currentFlashcard?.id {
                    lastAutoSpokenFlashcardID = flashcardID
                }
            }
        }
        .onChange(of: isVoiceOverEnabled) { _, nowEnabled in
            if nowEnabled {
                cancelSpeech()
            } else {
                prepareAudioForActiveBoard(words: audioPreheatWords)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            handleScenePhaseChange(newPhase)
        }
        .onDisappear {
            session.persistFlashcardProgressIfNeeded()
            quizAdvanceTask?.cancel()
            quizAdvanceTask = nil
            cancelSpeech()
            session.cancelPendingTasks()
        }
    }

    private var quizQuestionTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private var quizQuestionAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.14)
            : .easeInOut(duration: 0.22)
    }

    private var effectiveAutoSpeakDelayMilliseconds: Int {
        reduceMotion ? reduceMotionAutoSpeakDelayMilliseconds : autoSpeakDelayMilliseconds
    }

    private var effectiveFlashcardAutoSpeakDelayMilliseconds: Int {
        reduceMotion ? reduceMotionFlashcardAutoSpeakDelayMilliseconds : flashcardAutoSpeakDelayMilliseconds
    }

    private var stageTransitionKey: String {
        switch session.currentPhase {
        case .flashcard:
            return "flashcard"
        case .flashcardSummary:
            return "flashcardSummary"
        case .match, .matchMistakeReview:
            return "match"
        case .quiz:
            return "quiz"
        case .quizMistakeReview:
            return "quizReview"
        case .oddOneOut:
            return "oddOneOut"
        case .oddOneOutMistakeReview:
            return "oddOneOutReview"
        case .groupFind:
            return "groupFind"
        case .groupFindMistakeReview:
            return "groupFindReview"
        }
    }

    private var modeBadgeAnimationID: String {
        "\(session.currentMode.rawValue)-theme-\(progress.activeThemeIndex)"
    }

    private var modeBadgeGradient: LinearGradient {
        switch session.currentMode {
        case .flashcard, .basket, .match, .quiz, .oddOneOut, .groupFind:
            return activeTheme.gradient
        case .review:
            return LinearGradient(
                colors: [ForestColor.warning, ForestColor.error],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func stopPromptSpeechTask() {
        speechTask?.cancel()
        speechTask = nil
        activeSpeechTaskID = nil
        speechTaskOwner = nil
        if isPromptSpeaking {
            isPromptSpeaking = false
        }
        if isFlashcardSpeaking {
            isFlashcardSpeaking = false
        }
    }

    private func cancelSpeech(deactivateAudioSession: Bool = true) {
        stopPromptSpeechTask()
        if deactivateAudioSession {
            speaker.stop()
        } else {
            speaker.cancelCurrentSpeech()
        }
    }

    private func handleFlashcardSwipe(_ direction: FlashcardSwipeDirection) {
        cancelSpeech(deactivateAudioSession: false)
        session.swipeCurrentFlashcard(direction)
    }

    private func handleFlashcardUndo() {
        cancelSpeech(deactivateAudioSession: false)
        session.undoLastFlashcard()
    }

    private func handleFlashcardChange() {
        guard let card = session.currentFlashcard else {
            if session.currentPhase == .flashcardSummary {
                cancelSpeech(deactivateAudioSession: false)
            } else if speechTaskOwner == .flashcard {
                stopPromptSpeechTask()
            }
            return
        }

        stopPromptSpeechTask()
        scheduleAutoSpeak(for: card)
    }

    private func shouldAutoSpeak(for card: FlashcardCard) -> Bool {
        !isVoiceOverEnabled
            && scenePhase == .active
            && !isAssistantOpen
            && !session.isCurrentFlashcardFlipped
            && lastAutoSpokenFlashcardID != card.id
    }

    private func scheduleAutoSpeak(for card: FlashcardCard) {
        guard shouldAutoSpeak(for: card) else {
            if isFlashcardSpeaking {
                isFlashcardSpeaking = false
            }
            return
        }

        let taskID = UUID()
        speechTask?.cancel()
        activeSpeechTaskID = taskID
        speechTaskOwner = .flashcard
        if isFlashcardSpeaking {
            isFlashcardSpeaking = false
        }

        let cardID = card.id
        let word = card.frontTerm.word
        let delayMilliseconds = effectiveFlashcardAutoSpeakDelayMilliseconds

        speechTask = Task {
            defer {
                if activeSpeechTaskID == taskID {
                    activeSpeechTaskID = nil
                    speechTaskOwner = nil
                    if isFlashcardSpeaking {
                        isFlashcardSpeaking = false
                    }
                }
            }

            try? await Task.sleep(for: .milliseconds(delayMilliseconds))

            guard !Task.isCancelled,
                  activeSpeechTaskID == taskID,
                  scenePhase == .active,
                  !isVoiceOverEnabled,
                  !isAssistantOpen,
                  session.currentFlashcard?.id == cardID,
                  !session.isCurrentFlashcardFlipped,
                  lastAutoSpokenFlashcardID != cardID else {
                return
            }

            isFlashcardSpeaking = true
            let finished = await speaker.speakAndWait(word)

            guard !Task.isCancelled,
                  activeSpeechTaskID == taskID,
                  session.currentFlashcard?.id == cardID else {
                return
            }

            if finished {
                lastAutoSpokenFlashcardID = cardID
            }
        }
    }

    private func speakFlashcardTerm(_ term: SynonymTerm) {
        guard scenePhase == .active, !isAssistantOpen else { return }

        if let card = session.currentFlashcard,
           !session.isCurrentFlashcardFlipped,
           term.id == card.frontTerm.id {
            let taskID = UUID()
            speechTask?.cancel()
            activeSpeechTaskID = taskID
            speechTaskOwner = .flashcard
            lastAutoSpokenFlashcardID = card.id
            isFlashcardSpeaking = true

            let cardID = card.id
            let word = term.word

            speechTask = Task {
                defer {
                    if activeSpeechTaskID == taskID {
                        activeSpeechTaskID = nil
                        speechTaskOwner = nil
                        isFlashcardSpeaking = false
                    }
                }

                _ = await speaker.speakAndWait(word)
                guard !Task.isCancelled,
                      activeSpeechTaskID == taskID,
                      session.currentFlashcard?.id == cardID else {
                    return
                }
            }
            return
        }

        stopPromptSpeechTask()
        speaker.speak(term.word)
    }

    private func handleMatchTileTap(_ tile: MatchTile) {
        let shouldSpeak = !isVoiceOverEnabled && scenePhase == .active && !isAssistantOpen
        let outcome = session.tapMatchTile(tile)
        guard shouldSpeak, let spokenTerm = outcome.spokenTerm else {
            return
        }

        stopPromptSpeechTask()
        speaker.speak(spokenTerm.word)
    }

    private func handleQuizQuestionChange() {
        guard let question = session.activeQuizQuestion else {
            if session.isLevelComplete {
                cancelSpeech(deactivateAudioSession: true)
            } else if speechTaskOwner == .quiz {
                stopPromptSpeechTask()
            }
            return
        }

        // Cancel any previous prompt task without abruptly cutting off an in-flight match/option
        // pronunciation during the card slide; `scheduleAutoSpeak` waits cleanly if needed.
        stopPromptSpeechTask()
        scheduleAutoSpeak(for: question)
    }

    private func handleScenePhaseChange(_ newPhase: ScenePhase) {
        if newPhase != .active {
            session.persistFlashcardProgressIfNeeded()
            cancelSpeech()
        } else {
            resumeAudioFlowIfNeeded()
        }
    }

    private var audioPreheatWords: [String] {
        guard !session.isLevelComplete else { return [] }
        if let card = session.currentFlashcard {
            var words = [card.frontTerm.word] + card.backSynonyms.map(\.word)
            if let next = session.nextFlashcard {
                words.append(next.frontTerm.word)
            }
            if let third = session.thirdFlashcard {
                words.append(third.frontTerm.word)
            }
            return words
        }
        if session.currentPhase == .flashcardSummary {
            return Array(
                session.flashcardUnknownGroups
                    .flatMap { $0.terms.map(\.word) }
                    .prefix(12)
            )
        }
        if session.currentMatchData != nil {
            return session.activeMatchTiles.map(\.term.word)
        }
        if let question = session.activeQuizQuestion {
            return [question.prompt.word] + question.options.map(\.word)
        }
        if let oddQuestion = session.activeOddOneOutQuestion {
            return oddQuestion.cards.map(\.word)
        }
        if let groupFindQuestion = session.activeGroupFindQuestion {
            return Array(groupFindQuestion.options.map(\.word).prefix(16))
        }
        return []
    }

    private func prepareAudioForActiveBoard(words: [String]) {
        guard !isVoiceOverEnabled,
              scenePhase == .active,
              !isAssistantOpen,
              !session.isLevelComplete,
              !words.isEmpty else {
            return
        }
        speaker.prepareForPlayback(preheating: words)
    }

    private func resumeAudioFlowIfNeeded() {
        guard scenePhase == .active, !isAssistantOpen else { return }

        prepareAudioForActiveBoard(words: audioPreheatWords)

        if let card = session.currentFlashcard,
           !session.isCurrentFlashcardFlipped {
            scheduleAutoSpeak(for: card)
        } else if let question = session.activeQuizQuestion,
                  session.selectedCorrectOptionID == nil {
            scheduleAutoSpeak(for: question)
        }
    }

    private func shouldAutoSpeak(for question: QuizQuestion) -> Bool {
        !isVoiceOverEnabled
            && scenePhase == .active
            && !isAssistantOpen
            && lastAutoSpokenQuestionID != question.id
            && session.selectedCorrectOptionID == nil
    }

    private func scheduleAutoSpeak(for question: QuizQuestion) {
        guard shouldAutoSpeak(for: question) else {
            if isPromptSpeaking {
                isPromptSpeaking = false
            }
            return
        }

        let taskID = UUID()
        speechTask?.cancel()
        activeSpeechTaskID = taskID
        speechTaskOwner = .quiz
        if isPromptSpeaking {
            isPromptSpeaking = false
        }

        let questionID = question.id
        let word = question.prompt.word
        let delayMilliseconds = effectiveAutoSpeakDelayMilliseconds

        speechTask = Task {
            defer {
                if activeSpeechTaskID == taskID {
                    activeSpeechTaskID = nil
                    speechTaskOwner = nil
                    if isPromptSpeaking {
                        isPromptSpeaking = false
                    }
                }
            }

            try? await Task.sleep(for: .milliseconds(delayMilliseconds))

            // If the final matched tile from the Match phase is still finishing its word,
            // let it complete before starting the first Quiz question's prompt.
            var waitedForPriorSpeech = false
            while speaker.isSpeaking && !Task.isCancelled {
                waitedForPriorSpeech = true
                try? await Task.sleep(for: .milliseconds(30))
            }
            if waitedForPriorSpeech && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(55))
            }

            guard !Task.isCancelled,
                  activeSpeechTaskID == taskID,
                  scenePhase == .active,
                  !isVoiceOverEnabled,
                  !isAssistantOpen,
                  session.activeQuizQuestion?.id == questionID,
                  session.selectedCorrectOptionID == nil,
                  lastAutoSpokenQuestionID != questionID else {
                return
            }

            isPromptSpeaking = true
            let finished = await speaker.speakAndWait(word)

            guard !Task.isCancelled,
                  activeSpeechTaskID == taskID,
                  session.activeQuizQuestion?.id == questionID else {
                return
            }

            if finished {
                lastAutoSpokenQuestionID = questionID
            }
        }
    }

    private func handleQuizOptionSelection(_ option: SynonymTerm) {
        guard let question = session.activeQuizQuestion else { return }

        let shouldSpeakOption = !isVoiceOverEnabled && scenePhase == .active && !isAssistantOpen
        let outcome = session.selectQuizOption(option, deferAdvance: shouldSpeakOption)

        switch outcome {
        case .ignored:
            return

        case .wrong(let tappedOption):
            lastAutoSpokenQuestionID = question.id
            guard shouldSpeakOption else { return }
            stopPromptSpeechTask()
            speaker.speak(tappedOption.word)

        case .correct(let tappedOption, let minimumDelayMilliseconds):
            lastAutoSpokenQuestionID = question.id
            guard shouldSpeakOption else { return }
            stopPromptSpeechTask()
            quizAdvanceTask?.cancel()

            let expectedSessionID = session.sessionID
            let expectedQuestionID = question.id
            let word = tappedOption.word
            let settleMilliseconds = postAnswerSettleMilliseconds

            quizAdvanceTask = Task {
                let startedAt = ContinuousClock.now
                let finishedNaturally = await speaker.speakAndWait(word)
                guard !Task.isCancelled else { return }

                let elapsed = startedAt.duration(to: ContinuousClock.now)
                let remainingMinimum = Duration.milliseconds(minimumDelayMilliseconds) - elapsed
                let postSettle: Duration = finishedNaturally
                    ? .milliseconds(settleMilliseconds)
                    : .zero
                let extraWait = max(remainingMinimum, postSettle)
                if extraWait > .zero {
                    try? await Task.sleep(for: extraWait)
                }

                guard !Task.isCancelled,
                      session.sessionID == expectedSessionID,
                      session.activeQuizQuestion?.id == expectedQuestionID else {
                    return
                }
                quizAdvanceTask = nil
                session.advancePendingQuizQuestion()
            }
        }
    }

    private func handleOddOneOutCardTap(_ term: SynonymTerm) {
        let shouldSpeak = !isVoiceOverEnabled && scenePhase == .active && !isAssistantOpen
        let outcome = session.selectOddOneOutCard(term)

        guard shouldSpeak else { return }

        switch outcome {
        case .ignored:
            return
        case .wrong(let tappedTerm), .correct(let tappedTerm):
            stopPromptSpeechTask()
            speaker.speak(tappedTerm.word)
        }
    }

    private func handleGroupFindOptionTap(_ term: SynonymTerm) {
        let shouldSpeak = !isVoiceOverEnabled && scenePhase == .active && !isAssistantOpen
        let outcome = session.toggleGroupFindOption(term)

        guard shouldSpeak else { return }

        switch outcome {
        case .ignored, .deselected:
            return
        case .selected(let tappedTerm):
            stopPromptSpeechTask()
            speaker.speak(tappedTerm.word)
        }
    }

    private func handleGroupFindSubmit() {
        _ = session.submitGroupFindSelection()
    }

    private func speakQuestionManually(_ question: QuizQuestion) {
        guard session.selectedCorrectOptionID == nil,
              session.activeQuizQuestion?.id == question.id else {
            return
        }

        let taskID = UUID()
        speechTask?.cancel()
        activeSpeechTaskID = taskID
        speechTaskOwner = .quiz
        lastAutoSpokenQuestionID = question.id
        isPromptSpeaking = true

        let questionID = question.id
        let word = question.prompt.word

        speechTask = Task {
            defer {
                if activeSpeechTaskID == taskID {
                    activeSpeechTaskID = nil
                    speechTaskOwner = nil
                    isPromptSpeaking = false
                }
            }

            _ = await speaker.speakAndWait(word)
            guard !Task.isCancelled,
                  activeSpeechTaskID == taskID,
                  session.activeQuizQuestion?.id == questionID else {
                return
            }
        }
    }

    private func closeLevel() {
        session.persistFlashcardProgressIfNeeded()
        isAssistantOpen = false
        quizAdvanceTask?.cancel()
        quizAdvanceTask = nil
        cancelSpeech()
        session.cancelPendingTasks()
        onClose()
    }

    private func speakAssistantTerm(_ term: SynonymTerm) {
        guard !isVoiceOverEnabled, scenePhase == .active else { return }
        stopPromptSpeechTask()
        speaker.speak(term.word)
    }

    private func openAssistant() {
        isAssistantOpen = true
    }

    private func prepareAssistantContext() -> AssistantContext {
        cancelSpeech(deactivateAudioSession: false)
        let contextKey = session.assistantContextKey
        assistant.syncContext(key: contextKey)

        let preferredGroups = (session.currentEtap?.allGroups ?? []) + level.groups
        var terms: [SynonymTerm] = []
        var lookupsByFull: [String: AssistantTermLookup] = [:]

        func register(_ term: SynonymTerm, group: SynonymGroup?) {
            terms.append(term)
            let key = term.normalizedFull
            guard lookupsByFull[key] == nil else { return }
            let resolvedGroup = group ?? library.group(containing: term, preferredGroups: preferredGroups)
            lookupsByFull[key] = AssistantTermLookup(term: term, group: resolvedGroup)
        }

        if let card = session.currentFlashcard {
            if session.isCurrentFlashcardFlipped {
                register(card.frontTerm, group: card.group)
                for synonym in card.backSynonyms {
                    register(synonym, group: card.group)
                }
            } else {
                register(card.frontTerm, group: card.group)
            }
        } else if session.currentPhase == .flashcardSummary {
            for group in session.flashcardUnknownGroups {
                for term in group.terms {
                    register(term, group: group)
                }
            }
        } else if session.currentMatchData != nil {
            for tile in session.activeMatchTiles {
                register(tile.term, group: library.group(withID: tile.groupID))
            }
        } else if let question = session.activeQuizQuestion {
            let questionGroup = library.group(withID: question.groupID)
            register(question.prompt, group: questionGroup)
            for option in question.options {
                let optionGroup = option.id == question.correctAnswer.id ? questionGroup : nil
                register(option, group: optionGroup)
            }
        } else if let oddQuestion = session.activeOddOneOutQuestion {
            let pairGroup = library.group(withID: oddQuestion.groupID)
            for card in oddQuestion.cards {
                let cardGroup = (card.id == oddQuestion.synonymFirst.id || card.id == oddQuestion.synonymSecond.id)
                    ? pairGroup
                    : nil
                register(card, group: cardGroup)
            }
        } else if let groupFindQuestion = session.activeGroupFindQuestion {
            for option in groupFindQuestion.options {
                let optionGroup = groupFindQuestion.targetTermIDs.contains(option.id)
                    ? groupFindQuestion.group
                    : nil
                register(option, group: optionGroup)
            }
        }

        var seen: Set<String> = []
        var uniqueTerms = terms.filter { seen.insert($0.normalizedFull).inserted }
        if session.currentMatchData != nil
            || session.activeOddOneOutQuestion != nil
            || session.activeGroupFindQuestion != nil
            || session.currentPhase == .flashcardSummary {
            uniqueTerms.sort { $0.word.localizedCaseInsensitiveCompare($1.word) == .orderedAscending }
        }

        return AssistantContext(
            theme: activeTheme,
            levelTitle: level.title,
            visibleTerms: uniqueTerms,
            termLookups: lookupsByFull,
            contextKey: contextKey
        )
    }

    private func handleAssistantContextChange() {
        if isAssistantOpen {
            assistant.clearMessages(resettingContext: true)
        } else {
            assistant.syncContext(key: session.assistantContextKey)
        }
    }

    private func handleLevelCompletion() {
        guard session.isLevelComplete else { return }
        cancelSpeech(deactivateAudioSession: true)
        progress.recordCompletion(
            levelNumber: level.number,
            stars: session.earnedStars,
            accuracy: session.accuracy
        )
    }
}

#Preview("Gündüz") {
    let groups = [
        SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")]),
        SynonymGroup(terms: [SynonymTerm(raw: "overwhelming"), SynonymTerm(raw: "intense")]),
        SynonymGroup(terms: [SynonymTerm(raw: "demanding"), SynonymTerm(raw: "challenging")]),
        SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with"), SynonymTerm(raw: "handle"), SynonymTerm(raw: "manage")]),
        SynonymGroup(terms: [SynonymTerm(raw: "contract (disease)"), SynonymTerm(raw: "catch (disease)")]),
    ]
    let library = WordLibrary(groups: groups)
    LevelPlayView(
        level: library.levels[0],
        library: library,
        progress: ProgressStore(previewRecords: [:]),
        assistant: WordAssistantModel(previewMessages: []),
        onSelectNextLevel: { _ in },
        onReplay: {},
        onClose: {}
    )
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let groups = [
        SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")]),
        SynonymGroup(terms: [SynonymTerm(raw: "overwhelming"), SynonymTerm(raw: "intense")]),
        SynonymGroup(terms: [SynonymTerm(raw: "demanding"), SynonymTerm(raw: "challenging")]),
        SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with"), SynonymTerm(raw: "handle"), SynonymTerm(raw: "manage")]),
        SynonymGroup(terms: [SynonymTerm(raw: "contract (disease)"), SynonymTerm(raw: "catch (disease)")]),
    ]
    let library = WordLibrary(groups: groups)
    LevelPlayView(
        level: library.levels[0],
        library: library,
        progress: ProgressStore(previewRecords: [:]),
        assistant: WordAssistantModel(previewMessages: []),
        onSelectNextLevel: { _ in },
        onReplay: {},
        onClose: {}
    )
    .preferredColorScheme(.dark)
}
