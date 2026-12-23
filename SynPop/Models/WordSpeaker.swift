import AVFoundation
import Foundation
import Observation
import os

@Observable
@MainActor
final class WordSpeaker {
    private nonisolated enum AudioSessionMode: Equatable, Sendable {
        case inactive
        case warmUp
        case playback
    }

    private enum SessionEndAction {
        case keepActive
        case scheduleIdleDeactivation
    }

    private(set) var isSpeaking = false

    private let speechRateMultiplier: Float = 0.9
    private let warmUpTimeoutSeconds: Double = 3.0
    private let startWatchdogSeconds: Double = 0.85
    private let idleAudioSessionDeactivationSeconds: Double = 3.0

    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var hasWarmedUp = false
    @ObservationIgnored private var isWarmingUp = false
    @ObservationIgnored private var hasActiveUtterance = false
    @ObservationIgnored private var hasStartedActiveUtterance = false
    @ObservationIgnored private var activeUtteranceText = ""
    @ObservationIgnored private var activeUtteranceUTF16Length = 0
    @ObservationIgnored private var activeUtteranceRetryRemaining = 0
    @ObservationIgnored private var activeRequestID: UInt64 = 0
    @ObservationIgnored private var activeUtteranceToken: UInt64 = 0
    @ObservationIgnored private var activeCompletion: ((Bool) -> Void)?
    @ObservationIgnored private var startWatchdogTask: Task<Void, Never>?
    @ObservationIgnored private var safetyTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var idleDeactivationTask: Task<Void, Never>?

    init() {
        let engine = Engine()
        self.engine = engine
        engine.owner = self
    }

    /// Primes the voice catalog, AVAudioSession, and AVSpeechSynthesizer render pipeline silently
    /// during app launch so the very first spoken word plays without cold-start delay.
    func warmUp() async {
        guard !hasWarmedUp, !isWarmingUp, !isSpeaking else { return }
        hasWarmedUp = true

        guard !Task.isCancelled, !isSpeaking else { return }

        idleDeactivationTask?.cancel()
        idleDeactivationTask = nil

        activeRequestID &+= 1
        let requestID = activeRequestID
        activeUtteranceToken &+= 1
        let token = activeUtteranceToken
        hasActiveUtterance = true
        hasStartedActiveUtterance = false
        activeUtteranceText = "a"
        activeUtteranceUTF16Length = 1
        activeUtteranceRetryRemaining = 0
        isWarmingUp = true
        engine.markLatestToken(token)
        scheduleSafetyTimeout(for: token, durationSeconds: warmUpTimeoutSeconds)
        engine.enqueueWarmUp(token: token)

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled || self.activeRequestID != requestID || !self.hasActiveUtterance {
                    if self.activeRequestID == requestID && self.hasActiveUtterance {
                        self.cancelRequest(id: requestID)
                    }
                    continuation.resume()
                    return
                }

                self.activeCompletion = { _ in
                    continuation.resume()
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelRequest(id: requestID)
            }
        }

        isWarmingUp = false
        engine.enqueueDeactivateAudioSession(expectedMode: .warmUp, matchingToken: token)
    }

    func speak(_ text: String) {
        let normalized = Self.normalizeForSpeech(text)
        guard !normalized.isEmpty else { return }
        _ = startSpeaking(normalized)
    }

    @discardableResult
    func speakAndWait(_ text: String) async -> Bool {
        let normalized = Self.normalizeForSpeech(text)
        guard !normalized.isEmpty, !Task.isCancelled else { return false }

        let requestID = startSpeaking(normalized)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                if Task.isCancelled || self.activeRequestID != requestID || !self.hasActiveUtterance {
                    if self.activeRequestID == requestID && self.hasActiveUtterance {
                        self.cancelRequest(id: requestID)
                    }
                    continuation.resume(returning: false)
                    return
                }

                self.activeCompletion = { finishedNaturally in
                    continuation.resume(returning: finishedNaturally)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelRequest(id: requestID)
            }
        }
    }

    /// Interrupts any in-flight utterance without tearing down an active playback audio session,
    /// avoiding CoreAudio reactivation stalls during back-to-back question or tile transitions.
    func cancelCurrentSpeech() {
        guard hasActiveUtterance || isSpeaking || isWarmingUp else { return }
        let wasWarmingUp = isWarmingUp
        activeUtteranceToken &+= 1
        let cancelToken = activeUtteranceToken
        engine.markLatestToken(cancelToken)
        engine.enqueueStopSynthesizer(token: cancelToken, deactivateSession: wasWarmingUp)
        finishActiveUtterance(
            matching: nil,
            finishedNaturally: false,
            sessionAction: wasWarmingUp ? .keepActive : .scheduleIdleDeactivation
        )
    }

    /// Stops speech immediately and deactivates AVAudioSession asynchronously off the main thread.
    func stop() {
        idleDeactivationTask?.cancel()
        idleDeactivationTask = nil
        activeUtteranceToken &+= 1
        let stopToken = activeUtteranceToken
        engine.markLatestToken(stopToken)
        finishActiveUtterance(matching: nil, finishedNaturally: false, sessionAction: .keepActive)
        engine.enqueueStopSynthesizer(token: stopToken, deactivateSession: true)
    }

    private static func normalizeForSpeech(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func startSpeaking(_ normalized: String) -> UInt64 {
        idleDeactivationTask?.cancel()
        idleDeactivationTask = nil
        finishActiveUtterance(matching: nil, finishedNaturally: false, sessionAction: .keepActive)

        activeRequestID &+= 1
        let requestID = activeRequestID
        activeUtteranceToken &+= 1
        let token = activeUtteranceToken
        hasActiveUtterance = true
        hasStartedActiveUtterance = false
        activeUtteranceText = normalized
        activeUtteranceUTF16Length = normalized.utf16.count
        activeUtteranceRetryRemaining = 1
        isWarmingUp = false
        if !isSpeaking {
            isSpeaking = true
        }

        engine.markLatestToken(token)
        let timeoutSeconds = max(2.2, min(4.8, Double(normalized.count) * 0.14 + 1.6))
        scheduleSafetyTimeout(for: token, durationSeconds: timeoutSeconds)
        scheduleStartWatchdog(for: token)
        engine.enqueueSpeak(
            text: normalized,
            rate: AVSpeechUtteranceDefaultSpeechRate * speechRateMultiplier,
            token: token,
            resetEngine: false
        )
        return requestID
    }

    private func retryCurrentUtteranceWithFreshSynthesizer() -> Bool {
        guard hasActiveUtterance,
              !isWarmingUp,
              !hasStartedActiveUtterance,
              activeUtteranceRetryRemaining > 0,
              !activeUtteranceText.isEmpty else {
            return false
        }

        activeUtteranceRetryRemaining -= 1
        activeUtteranceToken &+= 1
        let retryToken = activeUtteranceToken
        engine.markLatestToken(retryToken)

        let timeoutSeconds = max(2.2, min(4.8, Double(activeUtteranceText.count) * 0.14 + 1.6))
        scheduleSafetyTimeout(for: retryToken, durationSeconds: timeoutSeconds)
        scheduleStartWatchdog(for: retryToken)
        engine.enqueueSpeak(
            text: activeUtteranceText,
            rate: AVSpeechUtteranceDefaultSpeechRate * speechRateMultiplier,
            token: retryToken,
            resetEngine: true
        )
        return true
    }

    private func cancelRequest(id: UInt64) {
        guard activeRequestID == id, hasActiveUtterance else { return }
        let wasWarmingUp = isWarmingUp
        activeUtteranceToken &+= 1
        let cancelToken = activeUtteranceToken
        engine.markLatestToken(cancelToken)
        engine.enqueueStopSynthesizer(token: cancelToken, deactivateSession: wasWarmingUp)
        finishActiveUtterance(
            matching: nil,
            finishedNaturally: false,
            sessionAction: wasWarmingUp ? .keepActive : .scheduleIdleDeactivation
        )
    }

    private func finishActiveUtterance(
        matching token: UInt64?,
        finishedNaturally: Bool,
        sessionAction: SessionEndAction
    ) {
        if let token, activeUtteranceToken != token || !hasActiveUtterance {
            return
        }

        startWatchdogTask?.cancel()
        startWatchdogTask = nil
        safetyTimeoutTask?.cancel()
        safetyTimeoutTask = nil
        hasActiveUtterance = false
        hasStartedActiveUtterance = false
        activeUtteranceText = ""
        activeUtteranceUTF16Length = 0
        activeUtteranceRetryRemaining = 0
        isWarmingUp = false
        if isSpeaking {
            isSpeaking = false
        }

        // Always resume waiting UI callers FIRST so interaction never waits on CoreAudio work.
        let completion = activeCompletion
        activeCompletion = nil
        completion?(finishedNaturally)

        switch sessionAction {
        case .keepActive:
            break
        case .scheduleIdleDeactivation:
            scheduleIdleAudioSessionDeactivation()
        }
    }

    private func scheduleStartWatchdog(for token: UInt64) {
        startWatchdogTask?.cancel()
        let delay = startWatchdogSeconds
        startWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled,
                  let self,
                  self.activeUtteranceToken == token,
                  self.hasActiveUtterance,
                  !self.hasStartedActiveUtterance else {
                return
            }

            if !self.retryCurrentUtteranceWithFreshSynthesizer() {
                self.engine.enqueueResetSynthesizerIfCurrent(token: token)
                self.finishActiveUtterance(
                    matching: token,
                    finishedNaturally: false,
                    sessionAction: .scheduleIdleDeactivation
                )
            }
        }
    }

    private func scheduleSafetyTimeout(for token: UInt64, durationSeconds: Double) {
        safetyTimeoutTask?.cancel()
        safetyTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(durationSeconds))
            guard !Task.isCancelled,
                  let self,
                  self.activeUtteranceToken == token,
                  self.hasActiveUtterance else {
                return
            }
            let wasWarmingUp = self.isWarmingUp
            let didActuallyStart = self.hasStartedActiveUtterance
            if wasWarmingUp {
                self.engine.enqueueStopIfCurrent(token: token)
            } else {
                // Resetting the synthesizer after a hung utterance prevents a wedged queue
                // from silencing the next spoken word.
                self.engine.enqueueResetSynthesizerIfCurrent(token: token)
            }
            self.finishActiveUtterance(
                matching: token,
                finishedNaturally: wasWarmingUp || didActuallyStart,
                sessionAction: wasWarmingUp ? .keepActive : .scheduleIdleDeactivation
            )
        }
    }

    private func scheduleIdleAudioSessionDeactivation() {
        idleDeactivationTask?.cancel()
        let delay = idleAudioSessionDeactivationSeconds
        let expectedToken = activeUtteranceToken
        idleDeactivationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled,
                  let self,
                  !self.isSpeaking,
                  !self.isWarmingUp,
                  !self.hasActiveUtterance,
                  self.activeUtteranceToken == expectedToken else {
                return
            }
            self.engine.enqueueDeactivateAudioSession(
                expectedMode: .playback,
                matchingToken: expectedToken
            )
        }
    }

    private func handleUtteranceStarted(token: UInt64) {
        guard hasActiveUtterance, activeUtteranceToken == token else { return }
        hasStartedActiveUtterance = true
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
    }

    private func handleWillSpeakRange(token: UInt64, rangeEnd: Int, wordLength: Int) {
        guard !isWarmingUp,
              hasActiveUtterance,
              activeUtteranceToken == token else {
            return
        }
        if !hasStartedActiveUtterance {
            hasStartedActiveUtterance = true
            startWatchdogTask?.cancel()
            startWatchdogTask = nil
        }
        guard rangeEnd >= activeUtteranceUTF16Length else {
            return
        }
        // Final word has begun speaking; tighten fallback in case iOS drops `didFinish`.
        let fallbackSeconds = max(1.05, min(2.4, Double(wordLength) * 0.11 + 0.65))
        scheduleSafetyTimeout(for: token, durationSeconds: fallbackSeconds)
    }

    private func handleUtteranceEnded(token: UInt64, finishedNaturally: Bool) {
        guard hasActiveUtterance, activeUtteranceToken == token else { return }

        // If iOS unexpectedly cancelled the utterance before it even started speaking,
        // rebuild the synthesizer and retry once before giving up.
        if !finishedNaturally, !hasStartedActiveUtterance, retryCurrentUtteranceWithFreshSynthesizer() {
            return
        }

        let action: SessionEndAction = isWarmingUp ? .keepActive : .scheduleIdleDeactivation
        finishActiveUtterance(
            matching: token,
            finishedNaturally: finishedNaturally,
            sessionAction: action
        )
    }

    // MARK: - Off-Main-Thread Speech & AudioSession Engine

    private nonisolated final class Engine: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        private struct UtteranceRef: @unchecked Sendable {
            let utterance: AVSpeechUtterance
        }

        private struct SharedState {
            var latestToken: UInt64 = 0
            var trackedUtterances: [ObjectIdentifier: (token: UInt64, ref: UtteranceRef)] = [:]
        }

        private let queue = DispatchQueue(
            label: "SynPop.WordSpeaker.Engine",
            qos: .userInitiated
        )
        private let stateLock = OSAllocatedUnfairLock(initialState: SharedState())

        // Exclusively accessed on `queue`.
        private var synthesizer: AVSpeechSynthesizer?
        private var preferredVoice: AVSpeechSynthesisVoice?
        private var hasResolvedVoice = false
        private var audioSessionMode: AudioSessionMode = .inactive
        private var sessionObservers: [NSObjectProtocol] = []

        // Assigned once during WordSpeaker.init before any work is queued.
        weak var owner: WordSpeaker?

        deinit {
            for observer in sessionObservers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func markLatestToken(_ token: UInt64) {
            stateLock.withLock { state in
                state.latestToken = token
            }
        }

        private func isCurrent(token: UInt64) -> Bool {
            stateLock.withLock { state in
                state.latestToken == token
            }
        }

        func enqueueWarmUp(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                let voice = resolveVoiceOnQueue()
                guard isCurrent(token: token) else { return }

                configureAudioSessionOnQueue(mode: .warmUp)
                let activeSynthesizer = getOrCreateSynthesizerOnQueue()

                let utterance = AVSpeechUtterance(string: "a")
                utterance.voice = voice
                utterance.volume = 0.0
                utterance.rate = AVSpeechUtteranceMaximumSpeechRate
                utterance.pitchMultiplier = 1.0
                utterance.preUtteranceDelay = 0
                utterance.postUtteranceDelay = 0

                guard isCurrent(token: token) else { return }
                trackUtterance(utterance, token: token)
                activeSynthesizer.speak(utterance)
            }
        }

        func enqueueSpeak(text: String, rate: Float, token: UInt64, resetEngine: Bool) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }

                if resetEngine {
                    resetSynthesizerOnQueue()
                    audioSessionMode = .inactive
                }

                configureAudioSessionOnQueue(mode: .playback)
                let activeSynthesizer = getOrCreateSynthesizerOnQueue()
                if !resetEngine, activeSynthesizer.isSpeaking || activeSynthesizer.isPaused {
                    activeSynthesizer.stopSpeaking(at: .immediate)
                }

                guard isCurrent(token: token) else { return }
                let utterance = AVSpeechUtterance(string: text)
                utterance.voice = resolveVoiceOnQueue()
                utterance.rate = rate
                utterance.pitchMultiplier = 1.0
                utterance.preUtteranceDelay = 0
                utterance.postUtteranceDelay = 0

                guard isCurrent(token: token) else { return }
                trackUtterance(utterance, token: token)
                activeSynthesizer.speak(utterance)
            }
        }

        func enqueueStopSynthesizer(token: UInt64, deactivateSession: Bool) {
            queue.async { [self] in
                if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
                    synthesizer.stopSpeaking(at: .immediate)
                }
                if deactivateSession, isCurrent(token: token) {
                    deactivateAudioSessionOnQueue(expectedMode: nil)
                }
            }
        }

        func enqueueStopIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
                    synthesizer.stopSpeaking(at: .immediate)
                }
            }
        }

        func enqueueResetSynthesizerIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                resetSynthesizerOnQueue()
            }
        }

        func enqueueDeactivateAudioSession(expectedMode: AudioSessionMode?, matchingToken token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                deactivateAudioSessionOnQueue(expectedMode: expectedMode)
            }
        }

        private func getOrCreateSynthesizerOnQueue() -> AVSpeechSynthesizer {
            if let synthesizer {
                return synthesizer
            }
            let created = AVSpeechSynthesizer()
            created.delegate = self
            synthesizer = created
            return created
        }

        private func resetSynthesizerOnQueue() {
            if let existing = synthesizer {
                existing.delegate = nil
                if existing.isSpeaking || existing.isPaused {
                    existing.stopSpeaking(at: .immediate)
                }
                synthesizer = nil
            }
        }

        private func resolveVoiceOnQueue() -> AVSpeechSynthesisVoice? {
            if !hasResolvedVoice {
                hasResolvedVoice = true
                preferredVoice = AVSpeechSynthesisVoice(language: "en-US")
                    ?? AVSpeechSynthesisVoice(language: "en-GB")
                    ?? AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix("en") }
            }
            return preferredVoice
        }

        private func registerAudioSessionObserversIfNeededOnQueue() {
            guard sessionObservers.isEmpty else { return }
            let center = NotificationCenter.default
            let session = AVAudioSession.sharedInstance()

            let interruptionObserver = center.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: session,
                queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.queue.async { [self] in
                    self.audioSessionMode = .inactive
                }
            }

            let mediaResetObserver = center.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: session,
                queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.queue.async { [self] in
                    self.audioSessionMode = .inactive
                    self.resetSynthesizerOnQueue()
                }
            }

            sessionObservers = [interruptionObserver, mediaResetObserver]
        }

        private func configureAudioSessionOnQueue(mode: AudioSessionMode) {
            registerAudioSessionObserversIfNeededOnQueue()
            guard audioSessionMode != mode else { return }
            let options: AVAudioSession.CategoryOptions = mode == .warmUp ? [.mixWithOthers] : [.duckOthers]
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio, options: options)
            if (try? session.setActive(true)) != nil {
                audioSessionMode = mode
            }
        }

        private func deactivateAudioSessionOnQueue(expectedMode: AudioSessionMode?) {
            guard audioSessionMode != .inactive else { return }
            if let expectedMode, audioSessionMode != expectedMode {
                return
            }
            audioSessionMode = .inactive
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }

        private func trackUtterance(_ utterance: AVSpeechUtterance, token: UInt64) {
            let utteranceID = ObjectIdentifier(utterance)
            let ref = UtteranceRef(utterance: utterance)
            stateLock.withLock { state in
                state.trackedUtterances[utteranceID] = (token, ref)
                if state.trackedUtterances.count > 6 {
                    state.trackedUtterances = state.trackedUtterances.filter {
                        $0.value.token + 4 >= token
                    }
                }
            }
        }

        private func token(for utterance: AVSpeechUtterance, removing: Bool) -> UInt64? {
            let utteranceID = ObjectIdentifier(utterance)
            return stateLock.withLock { state in
                if removing {
                    return state.trackedUtterances.removeValue(forKey: utteranceID)?.token
                }
                return state.trackedUtterances[utteranceID]?.token
            }
        }

        func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didStart utterance: AVSpeechUtterance
        ) {
            guard let token = token(for: utterance, removing: false) else { return }
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleUtteranceStarted(token: token)
            }
        }

        func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            willSpeakRangeOfSpeechString characterRange: NSRange,
            utterance: AVSpeechUtterance
        ) {
            guard let token = token(for: utterance, removing: false) else { return }
            let rangeEnd = characterRange.location + characterRange.length
            let wordLength = characterRange.length
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleWillSpeakRange(token: token, rangeEnd: rangeEnd, wordLength: wordLength)
            }
        }

        func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didFinish utterance: AVSpeechUtterance
        ) {
            guard let token = token(for: utterance, removing: true) else { return }
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleUtteranceEnded(token: token, finishedNaturally: true)
            }
        }

        func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didCancel utterance: AVSpeechUtterance
        ) {
            guard let token = token(for: utterance, removing: true) else { return }
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleUtteranceEnded(token: token, finishedNaturally: false)
            }
        }
    }
}
