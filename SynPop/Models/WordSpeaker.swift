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
    private let warmUpSampleWord = "hello"
    private let warmUpTimeoutSeconds: Double = 3.5
    private let initialStartWatchdogSeconds: Double = 1.65
    private let startWatchdogSeconds: Double = 0.85
    private let idleAudioSessionDeactivationSeconds: Double = 8.0
    private let maxPreheatedWordsPerBatch = 16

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
    @ObservationIgnored private var prepareGeneration: UInt64 = 0
    @ObservationIgnored private var activeCompletion: ((Bool) -> Void)?
    @ObservationIgnored private var startWatchdogTask: Task<Void, Never>?
    @ObservationIgnored private var safetyTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var idleDeactivationTask: Task<Void, Never>?

    init() {
        let engine = Engine()
        self.engine = engine
        engine.owner = self
    }

    /// Primes the voice catalog, TTS synthesis pipeline, and CoreAudio HAL in parallel during launch
    /// so the very first spoken word synthesizes and plays without cold-start delay.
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
        activeUtteranceText = warmUpSampleWord
        activeUtteranceUTF16Length = warmUpSampleWord.utf16.count
        activeUtteranceRetryRemaining = 0
        isWarmingUp = true
        engine.markLatestToken(token)
        scheduleSafetyTimeout(for: token, durationSeconds: warmUpTimeoutSeconds)
        engine.enqueueWarmUp(
            sampleWord: warmUpSampleWord,
            rate: AVSpeechUtteranceDefaultSpeechRate * speechRateMultiplier,
            token: token
        )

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
    }

    /// Wakes the non-ducking playback session + AVAudioEngine and pre-synthesizes visible words
    /// into the RAM PCM cache before the user's first tap. Never interrupts active speech.
    func prepareForPlayback(preheating words: [String] = []) {
        var seen: Set<String> = []
        var normalizedWords: [String] = []
        normalizedWords.reserveCapacity(min(words.count, maxPreheatedWordsPerBatch))

        for raw in words {
            let normalized = Self.normalizeForSpeech(raw)
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { continue }
            normalizedWords.append(normalized)
            if normalizedWords.count >= maxPreheatedWordsPerBatch {
                break
            }
        }

        let thermalState = ProcessInfo.processInfo.thermalState
        let allowPreheating = thermalState != .serious && thermalState != .critical

        prepareGeneration &+= 1
        let generation = prepareGeneration
        engine.markLatestPrepareGeneration(generation)

        if !isSpeaking && !isWarmingUp && !hasActiveUtterance {
            scheduleIdleAudioSessionDeactivation()
        }

        engine.enqueuePrepareForPlayback(
            words: normalizedWords,
            rate: AVSpeechUtteranceDefaultSpeechRate * speechRateMultiplier,
            allowPreheating: allowPreheating,
            prepareGeneration: generation
        )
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
        prepareGeneration &+= 1
        engine.markLatestToken(cancelToken)
        engine.markLatestPrepareGeneration(prepareGeneration)
        engine.enqueueStopPlayback(token: cancelToken, deactivateSession: wasWarmingUp)
        finishActiveUtterance(
            matching: nil,
            finishedNaturally: false,
            sessionAction: wasWarmingUp ? .keepActive : .scheduleIdleDeactivation
        )
    }

    /// Stops speech immediately, halts AVAudioEngine, and deactivates AVAudioSession asynchronously
    /// off the main thread.
    func stop() {
        idleDeactivationTask?.cancel()
        idleDeactivationTask = nil
        activeUtteranceToken &+= 1
        let stopToken = activeUtteranceToken
        prepareGeneration &+= 1
        engine.markLatestToken(stopToken)
        engine.markLatestPrepareGeneration(prepareGeneration)
        finishActiveUtterance(matching: nil, finishedNaturally: false, sessionAction: .keepActive)
        engine.enqueueStopPlayback(token: stopToken, deactivateSession: true)
    }

    private static func normalizeForSpeech(_ text: String) -> String {
        text
            .replacing("\u{2019}", with: "'")
            .replacing("\u{2018}", with: "'")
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
        scheduleStartWatchdog(for: token, delaySeconds: initialStartWatchdogSeconds)
        engine.enqueueSpeak(
            text: normalized,
            rate: AVSpeechUtteranceDefaultSpeechRate * speechRateMultiplier,
            token: token,
            forceDirectFallback: false,
            resetDirectSynthesizer: false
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
        scheduleStartWatchdog(for: retryToken, delaySeconds: startWatchdogSeconds)
        engine.enqueueSpeak(
            text: activeUtteranceText,
            rate: AVSpeechUtteranceDefaultSpeechRate * speechRateMultiplier,
            token: retryToken,
            forceDirectFallback: true,
            resetDirectSynthesizer: true
        )
        return true
    }

    private func cancelRequest(id: UInt64) {
        guard activeRequestID == id, hasActiveUtterance else { return }
        let wasWarmingUp = isWarmingUp
        activeUtteranceToken &+= 1
        let cancelToken = activeUtteranceToken
        prepareGeneration &+= 1
        engine.markLatestToken(cancelToken)
        engine.markLatestPrepareGeneration(prepareGeneration)
        engine.enqueueStopPlayback(token: cancelToken, deactivateSession: wasWarmingUp)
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

    private func scheduleStartWatchdog(for token: UInt64, delaySeconds: Double) {
        startWatchdogTask?.cancel()
        startWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard !Task.isCancelled,
                  let self,
                  self.activeUtteranceToken == token,
                  self.hasActiveUtterance,
                  !self.hasStartedActiveUtterance else {
                return
            }

            if !self.retryCurrentUtteranceWithFreshSynthesizer() {
                self.engine.enqueueResetDirectSynthesizerIfCurrent(token: token)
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
                self.engine.enqueueStopWarmUpIfCurrent(token: token)
            } else {
                self.engine.enqueueRecoverFromTimeoutIfCurrent(token: token)
            }
            self.finishActiveUtterance(
                matching: token,
                finishedNaturally: wasWarmingUp || didActuallyStart,
                sessionAction: .scheduleIdleDeactivation
            )
        }
    }

    private func scheduleIdleAudioSessionDeactivation() {
        idleDeactivationTask?.cancel()
        let delay = idleAudioSessionDeactivationSeconds
        let expectedToken = activeUtteranceToken
        let expectedPrepareGeneration = prepareGeneration
        idleDeactivationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled,
                  let self,
                  !self.isSpeaking,
                  !self.isWarmingUp,
                  !self.hasActiveUtterance,
                  self.activeUtteranceToken == expectedToken,
                  self.prepareGeneration == expectedPrepareGeneration else {
                return
            }
            self.engine.enqueueDeactivateAudioSession(
                expectedMode: nil,
                matchingToken: expectedToken,
                matchingPrepareGeneration: expectedPrepareGeneration
            )
        }
    }

    private func handleUtteranceStarted(token: UInt64) {
        guard hasActiveUtterance, activeUtteranceToken == token else { return }
        hasStartedActiveUtterance = true
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
    }

    private func handleFallbackDirectSpeakQueued(token: UInt64) {
        guard !isWarmingUp,
              hasActiveUtterance,
              activeUtteranceToken == token,
              !hasStartedActiveUtterance else {
            return
        }
        // Reset the start watchdog cleanly when falling back from `write()` to direct `speak()`.
        scheduleStartWatchdog(for: token, delaySeconds: startWatchdogSeconds)
    }

    private func handleTrimmedPlaybackStarted(token: UInt64, expectedDurationSeconds: Double) {
        guard !isWarmingUp, hasActiveUtterance, activeUtteranceToken == token else { return }
        hasStartedActiveUtterance = true
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
        // We know the exact trimmed audio length + current output presentation latency,
        // so tighten the fallback guard right around the true end of playback.
        let timeoutSeconds = max(0.45, expectedDurationSeconds + 0.45)
        scheduleSafetyTimeout(for: token, durationSeconds: timeoutSeconds)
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
        // Fallback path only: tighten guard in case iOS drops `didFinish`.
        let fallbackSeconds = max(0.85, min(2.2, Double(wordLength) * 0.10 + 0.55))
        scheduleSafetyTimeout(for: token, durationSeconds: fallbackSeconds)
    }

    private func handleUtteranceEnded(token: UInt64, finishedNaturally: Bool) {
        guard hasActiveUtterance, activeUtteranceToken == token else { return }

        // If iOS unexpectedly cancelled the utterance before it even started speaking,
        // rebuild the synthesizer and retry once before giving up.
        if !finishedNaturally, !hasStartedActiveUtterance, retryCurrentUtteranceWithFreshSynthesizer() {
            return
        }

        finishActiveUtterance(
            matching: token,
            finishedNaturally: finishedNaturally,
            sessionAction: .scheduleIdleDeactivation
        )
    }

    // MARK: - Off-Main-Thread Trimmed-PCM & Fallback Speech Engine

    private nonisolated final class Engine: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        private struct UtteranceRef: @unchecked Sendable {
            let utterance: AVSpeechUtterance
        }

        private enum BufferUtteranceKind: Sendable {
            case warmUp(token: UInt64)
            case interactive(token: UInt64, cacheKey: String, text: String, rate: Float)
            case preheat(opID: UInt64, generation: UInt64, cacheKey: String)
        }

        private struct SharedState {
            var latestToken: UInt64 = 0
            var latestPrepareGeneration: UInt64 = 0
            var trackedUtterances: [ObjectIdentifier: (token: UInt64, ref: UtteranceRef)] = [:]
            var trackedBufferUtterances: [ObjectIdentifier: (kind: BufferUtteranceKind, ref: UtteranceRef)] = [:]
        }

        private enum BufferInitializationError: Error {
            case missingChannelData
        }

        private struct CachedClip: Sendable {
            let buffer: AVReadOnlyAudioPCMBuffer
            var lastAccessTick: UInt64
        }

        private let queue = DispatchQueue(
            label: "SynPop.WordSpeaker.Engine",
            qos: .userInitiated
        )
        private let stateLock = OSAllocatedUnfairLock(initialState: SharedState())

        // Silence-trimming & cache tuning (verified across soft fricatives -th/-f/-s/-sh and plosives).
        private let silenceAmplitudeThreshold: Float = 0.001
        private let leadingPadSeconds: Double = 0.005
        private let trailingPadSeconds: Double = 0.015
        private let fadeInSeconds: Double = 0.003
        private let fadeOutSeconds: Double = 0.008
        private let warmSynthesisFallbackSeconds: Double = 0.75
        private let coldSynthesisFallbackSeconds: Double = 1.15
        private let synthesisGraceExtensionSeconds: Double = 0.60
        private let preheatWordTimeoutSeconds: Double = 1.20
        private let warmUpHALPrimeGuardSeconds: Double = 0.35
        private let didFinishBackupDelaySeconds: Double = 0.015
        private let maxCachedClips = 64
        private let maxCachedFrames = 1_000_000
        private let standardPlaybackVolume: Float = 1.0
        private let mixedPlaybackVolume: Float = 0.75

        // Exclusively accessed on `queue`.
        private var bufferSynthesizer: AVSpeechSynthesizer?
        private var directSynthesizer: AVSpeechSynthesizer?
        private var audioEngine: AVAudioEngine?
        private var playerNode: AVAudioPlayerNode?
        private var connectedEngineFormat: AVAudioFormat?
        private var knownSampleRate: Double?
        private var audioEngineNeedsReconnect = true
        private var preferredVoice: AVSpeechSynthesisVoice?
        private var hasResolvedVoice = false
        private var audioSessionMode: AudioSessionMode = .inactive
        private var sessionObservers: [NSObjectProtocol] = []
        private var engineConfigObserver: NSObjectProtocol?

        private struct PromotedPreheatTarget {
            let token: UInt64
            let cacheKey: String
            let text: String
            let rate: Float
        }

        private var activeWriteToken: UInt64 = 0
        private var activePlaybackToken: UInt64 = 0
        private var activeDirectSpeakToken: UInt64 = 0
        private var isBufferSynthesizerBusy = false
        private var pendingWriteSamples: [Float] = []
        private var pendingWriteSampleRate: Double = 0
        private var consecutiveWriteFailures = 0
        private var hasCompletedSuccessfulWrite = false
        private var preferDirectSpeakFallback = false

        // Parallel Splash warm-up coordination (exclusively accessed on `queue`).
        private var warmUpToken: UInt64 = 0
        private var warmUpWriteCompleted = false
        private var warmUpHALPrimed = false
        private var warmUpHALPrimeID: UInt64 = 0
        private var warmUpProducedSampleRate: Double?
        private var warmUpDidReprimeSampleRate = false

        // Background board-word preheating (exclusively accessed on `queue`).
        private var pendingPreheatWords: [String] = []
        private var pendingPreheatRate: Float = AVSpeechUtteranceDefaultSpeechRate * 0.9
        private var pendingPreheatGeneration: UInt64 = 0
        private var activePreheatOpID: UInt64 = 0
        private var activePreheatWord: String?
        private var activePreheatCacheKey: String?
        private var promotedPreheatTarget: PromotedPreheatTarget?
        private var pendingPreheatSamples: [Float] = []
        private var pendingPreheatSampleRate: Double = 0

        private var isAudioIdleOnQueue: Bool {
            activeWriteToken == 0
                && activePlaybackToken == 0
                && activeDirectSpeakToken == 0
                && warmUpToken == 0
                && promotedPreheatTarget == nil
                && !(directSynthesizer?.isSpeaking ?? false)
        }

        private var clipCache: [String: CachedClip] = [:]
        private var totalCachedFrames = 0
        private var cacheAccessClock: UInt64 = 0

        // Assigned once during WordSpeaker.init before any work is queued.
        weak var owner: WordSpeaker?

        deinit {
            let center = NotificationCenter.default
            for observer in sessionObservers {
                center.removeObserver(observer)
            }
            if let engineConfigObserver {
                center.removeObserver(engineConfigObserver)
            }
        }

        func markLatestToken(_ token: UInt64) {
            stateLock.withLock { state in
                state.latestToken = token
            }
        }

        func markLatestPrepareGeneration(_ generation: UInt64) {
            stateLock.withLock { state in
                state.latestPrepareGeneration = generation
            }
        }

        private func isCurrent(token: UInt64) -> Bool {
            stateLock.withLock { state in
                state.latestToken == token
            }
        }

        private func isCurrentPrepareGeneration(_ generation: UInt64) -> Bool {
            stateLock.withLock { state in
                state.latestPrepareGeneration == generation
            }
        }

        // MARK: - Warm Up & Board Preheating

        func enqueueWarmUp(sampleWord: String, rate: Float, token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                let voice = resolveVoiceOnQueue()
                guard isCurrent(token: token) else { return }

                let estimatedSampleRate = Self.sampleRate(from: voice) ?? 22_050.0
                knownSampleRate = estimatedSampleRate

                warmUpToken = token
                warmUpWriteCompleted = false
                warmUpHALPrimed = false
                warmUpProducedSampleRate = nil
                warmUpDidReprimeSampleRate = false

                // Kick off out-of-process TTS synthesis FIRST, then prime AVAudioSession +
                // AVAudioEngine / CoreAudio HAL in parallel so Splash finishes in max(TTS, HAL)
                // instead of TTS + HAL and keeps HAL warmed even if cold TTS takes longer.
                stopBufferSynthesizerIfBusyOnQueue()
                let synth = getOrCreateBufferSynthesizerOnQueue()

                let utterance = AVSpeechUtterance(string: sampleWord)
                utterance.voice = voice
                utterance.rate = rate
                utterance.pitchMultiplier = 1.0
                utterance.preUtteranceDelay = 0
                utterance.postUtteranceDelay = 0

                activeWriteToken = token
                pendingWriteSamples.removeAll(keepingCapacity: true)
                pendingWriteSampleRate = 0
                isBufferSynthesizerBusy = true
                trackBufferUtterance(utterance, kind: .warmUp(token: token))

                synth.write(utterance) { [weak self] buffer in
                    guard let self, let pcm = buffer as? AVAudioPCMBuffer else { return }
                    let frameCount = Int(pcm.frameLength)
                    if frameCount == 0 {
                        self.queue.async { [self] in
                            self.finishWarmUpWriteOnQueue(token: token, voice: voice)
                        }
                        return
                    }

                    if let extracted = Self.extractMonoFloatSamples(from: pcm) {
                        self.queue.async { [self] in
                            guard self.activeWriteToken == token else { return }
                            if self.pendingWriteSampleRate == 0 {
                                self.pendingWriteSampleRate = extracted.sampleRate
                            }
                            if self.pendingWriteSamples.isEmpty {
                                // Only need to confirm non-empty audio during warm-up.
                                self.pendingWriteSamples = [extracted.samples.first ?? 0]
                            }
                        }
                    }
                }

                startWarmUpHALPrimeOnQueue(sampleRate: estimatedSampleRate, token: token)
            }
        }

        private func finishWarmUpWriteOnQueue(token: UInt64, voice: AVSpeechSynthesisVoice?) {
            guard activeWriteToken == token else { return }
            activeWriteToken = 0
            isBufferSynthesizerBusy = false

            let producedAudio = !pendingWriteSamples.isEmpty
            let sampleRate = pendingWriteSampleRate
            pendingWriteSamples.removeAll(keepingCapacity: false)
            pendingWriteSampleRate = 0

            guard warmUpToken == token, isCurrent(token: token) else { return }
            if producedAudio, sampleRate > 0 {
                consecutiveWriteFailures = 0
                preferDirectSpeakFallback = false
                hasCompletedSuccessfulWrite = true
                knownSampleRate = sampleRate
                warmUpWriteCompleted = true
                warmUpProducedSampleRate = sampleRate
                checkWarmUpCompletionOnQueue(token: token)
            } else {
                // Voice did not emit PCM buffers; fall back to direct speak warm-up.
                preferDirectSpeakFallback = true
                warmUpToken = 0
                warmUpHALPrimeID &+= 1
                stopAudioEngineOnQueue()
                startDirectWarmUpOnQueue(token: token, voice: voice)
            }
        }

        private func startWarmUpHALPrimeOnQueue(sampleRate: Double, token: UInt64) {
            guard warmUpToken == token, isCurrent(token: token) else { return }
            guard let format = Self.makeMonoFloatFormat(sampleRate: sampleRate),
                  let silentBuffer = Self.makeSilentBuffer(format: format, frameCount: 32) else {
                warmUpHALPrimed = true
                checkWarmUpCompletionOnQueue(token: token)
                return
            }

            // Use `.mixWithOthers` so priming CoreAudio HAL + AVAudioEngine during Splash
            // never ducks background music while waking the hardware audio pipeline early.
            configureAudioSessionOnQueue(mode: .warmUp)

            do {
                let (audioEngine, playerNode) = try prepareAudioEngineOnQueue(for: format)
                guard warmUpToken == token, isCurrent(token: token) else { return }
                audioEngine.prepare()
                if !audioEngine.isRunning {
                    try audioEngine.start()
                }

                playerNode.stop()
                playerNode.volume = 0.0

                warmUpHALPrimeID &+= 1
                let primeID = warmUpHALPrimeID

                queue.asyncAfter(deadline: .now() + warmUpHALPrimeGuardSeconds) { [weak self] in
                    guard let self,
                          self.warmUpToken == token,
                          self.warmUpHALPrimeID == primeID,
                          !self.warmUpHALPrimed else {
                        return
                    }
                    self.warmUpHALPrimed = true
                    self.checkWarmUpCompletionOnQueue(token: token)
                }

                playerNode.scheduleBuffer(
                    silentBuffer,
                    atTime: nil,
                    options: [],
                    completionCallbackType: .dataPlayedBack
                ) { [weak self] in
                    guard let self else { return }
                    self.queue.async { [self] in
                        guard self.warmUpToken == token,
                              self.warmUpHALPrimeID == primeID,
                              !self.warmUpHALPrimed else {
                            return
                        }
                        self.warmUpHALPrimed = true
                        self.checkWarmUpCompletionOnQueue(token: token)
                    }
                }

                try playerNode.playAudio()
            } catch {
                resetAudioEngineOnQueue()
                warmUpHALPrimed = true
                checkWarmUpCompletionOnQueue(token: token)
            }
        }

        private func checkWarmUpCompletionOnQueue(token: UInt64) {
            guard warmUpToken == token, isCurrent(token: token) else { return }
            guard warmUpWriteCompleted && warmUpHALPrimed else { return }

            if let actualRate = warmUpProducedSampleRate,
               !warmUpDidReprimeSampleRate,
               connectedEngineFormat?.sampleRate != actualRate {
                warmUpDidReprimeSampleRate = true
                warmUpHALPrimed = false
                startWarmUpHALPrimeOnQueue(sampleRate: actualRate, token: token)
                return
            }

            warmUpToken = 0
            // Stop the audio render thread while on LevelMapView, but keep the `.mixWithOthers`
            // AVAudioSession warm for the 8s idle window so CoreAudio HAL stays awake and
            // `.AVAudioEngineConfigurationChange` is not triggered before the user opens a level.
            stopAudioEngineOnQueue()
            notifyWarmUpFinishedOnMain(token: token)
        }

        private func notifyWarmUpFinishedOnMain(token: UInt64) {
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleUtteranceEnded(token: token, finishedNaturally: true)
            }
        }

        private func startDirectWarmUpOnQueue(token: UInt64, voice: AVSpeechSynthesisVoice?) {
            guard isCurrent(token: token) else { return }
            configureAudioSessionOnQueue(mode: .warmUp)
            let activeSynthesizer = getOrCreateDirectSynthesizerOnQueue()

            let utterance = AVSpeechUtterance(string: "hello")
            utterance.voice = voice
            utterance.volume = 0.0
            utterance.rate = AVSpeechUtteranceMaximumSpeechRate
            utterance.pitchMultiplier = 1.0
            utterance.preUtteranceDelay = 0
            utterance.postUtteranceDelay = 0

            guard isCurrent(token: token) else { return }
            activeDirectSpeakToken = token
            trackUtterance(utterance, token: token)
            activeSynthesizer.speak(utterance)
        }

        func enqueuePrepareForPlayback(
            words: [String],
            rate: Float,
            allowPreheating: Bool,
            prepareGeneration: UInt64
        ) {
            queue.async { [self] in
                guard isCurrentPrepareGeneration(prepareGeneration) else { return }

                let voice = resolveVoiceOnQueue()
                let sampleRate = knownSampleRate ?? Self.sampleRate(from: voice) ?? 22_050.0
                knownSampleRate = sampleRate

                let isAudioIdle = isAudioIdleOnQueue

                // Never reconfigure AVAudioSession or poke AVAudioEngine while any word is
                // actively speaking (including direct fallback speech during Match → Yanlış Tekrarı).
                if isAudioIdle {
                    configureAudioSessionOnQueue(mode: .playback)
                    if !preferDirectSpeakFallback {
                        ensureAudioEngineRunningOnQueue(sampleRate: sampleRate, primeIfCold: true)
                    }
                }

                guard allowPreheating, !preferDirectSpeakFallback else {
                    pendingPreheatWords.removeAll(keepingCapacity: false)
                    return
                }

                let uncachedWords = words.filter { word in
                    let key = makeCacheKey(text: word, rate: rate, voice: voice)
                    return clipCache[key] == nil
                }

                pendingPreheatGeneration = prepareGeneration
                pendingPreheatRate = rate
                pendingPreheatWords = uncachedWords

                if isAudioIdle && activePreheatOpID == 0 && !uncachedWords.isEmpty {
                    startNextPreheatOnQueue()
                }
            }
        }

        private func resumePreheatIfPossibleOnQueue() {
            guard isAudioIdleOnQueue,
                  activePreheatOpID == 0,
                  !preferDirectSpeakFallback,
                  !pendingPreheatWords.isEmpty,
                  isCurrentPrepareGeneration(pendingPreheatGeneration) else {
                return
            }
            startNextPreheatOnQueue()
        }

        private func startNextPreheatOnQueue() {
            guard isAudioIdleOnQueue,
                  activePreheatOpID == 0,
                  !preferDirectSpeakFallback,
                  isCurrentPrepareGeneration(pendingPreheatGeneration) else {
                return
            }

            let voice = resolveVoiceOnQueue()
            let rate = pendingPreheatRate
            let generation = pendingPreheatGeneration

            while !pendingPreheatWords.isEmpty {
                let word = pendingPreheatWords.removeFirst()
                let cacheKey = makeCacheKey(text: word, rate: rate, voice: voice)
                if clipCache[cacheKey] != nil {
                    continue
                }

                stopBufferSynthesizerIfBusyOnQueue()
                let synth = getOrCreateBufferSynthesizerOnQueue()

                let utterance = AVSpeechUtterance(string: word)
                utterance.voice = voice
                utterance.rate = rate
                utterance.pitchMultiplier = 1.0
                utterance.preUtteranceDelay = 0
                utterance.postUtteranceDelay = 0

                activePreheatOpID &+= 1
                if activePreheatOpID == 0 { activePreheatOpID = 1 }
                let opID = activePreheatOpID
                activePreheatWord = word
                activePreheatCacheKey = cacheKey
                promotedPreheatTarget = nil
                pendingPreheatSamples.removeAll(keepingCapacity: true)
                pendingPreheatSampleRate = 0
                isBufferSynthesizerBusy = true
                trackBufferUtterance(
                    utterance,
                    kind: .preheat(opID: opID, generation: generation, cacheKey: cacheKey)
                )

                queue.asyncAfter(deadline: .now() + preheatWordTimeoutSeconds) { [weak self] in
                    guard let self,
                          self.activePreheatOpID == opID,
                          self.promotedPreheatTarget == nil else {
                        return
                    }
                    self.activePreheatOpID = 0
                    self.activePreheatWord = nil
                    self.activePreheatCacheKey = nil
                    self.pendingPreheatSamples.removeAll(keepingCapacity: false)
                    self.pendingPreheatSampleRate = 0
                    self.pendingPreheatWords.removeAll(keepingCapacity: false)
                    self.stopBufferSynthesizerIfBusyOnQueue()
                }

                synth.write(utterance) { [weak self] buffer in
                    guard let self, let pcm = buffer as? AVAudioPCMBuffer else { return }
                    let frameCount = Int(pcm.frameLength)
                    if frameCount == 0 {
                        self.queue.async { [self] in
                            self.finishPreheatWriteOnQueue(
                                opID: opID,
                                generation: generation,
                                cacheKey: cacheKey
                            )
                        }
                        return
                    }

                    guard let extracted = Self.extractMonoFloatSamples(from: pcm) else { return }
                    self.queue.async { [self] in
                        guard self.activePreheatOpID == opID else { return }
                        if self.pendingPreheatSampleRate == 0 {
                            self.pendingPreheatSampleRate = extracted.sampleRate
                        }
                        self.pendingPreheatSamples.append(contentsOf: extracted.samples)
                    }
                }
                return
            }
        }

        private func finishPreheatWriteOnQueue(opID: UInt64, generation: UInt64, cacheKey: String) {
            guard activePreheatOpID == opID else { return }
            let promoted = promotedPreheatTarget
            activePreheatOpID = 0
            activePreheatWord = nil
            activePreheatCacheKey = nil
            promotedPreheatTarget = nil
            isBufferSynthesizerBusy = false

            let collectedSamples = pendingPreheatSamples
            let sampleRate = pendingPreheatSampleRate
            pendingPreheatSamples.removeAll(keepingCapacity: false)
            pendingPreheatSampleRate = 0

            let trimmedBuffer = buildTrimmedBuffer(samples: collectedSamples, sampleRate: sampleRate)
            if let trimmedBuffer {
                knownSampleRate = sampleRate
                hasCompletedSuccessfulWrite = true
                storeCachedClipOnQueue(trimmedBuffer, forKey: cacheKey)
            }

            if let promoted, isCurrent(token: promoted.token) {
                if let trimmedBuffer {
                    consecutiveWriteFailures = 0
                    playTrimmedBufferOnQueue(
                        trimmedBuffer,
                        text: promoted.text,
                        rate: promoted.rate,
                        token: promoted.token
                    )
                } else {
                    recordWriteFailureOnQueue()
                    startDirectSpeakOnQueue(
                        text: promoted.text,
                        rate: promoted.rate,
                        token: promoted.token,
                        resetSynthesizer: false
                    )
                }
                return
            }

            // Resume using the latest `pendingPreheatGeneration` so newly arrived boards
            // (such as entering Yanlış Tekrarı while an earlier preheat finished) are never stranded.
            resumePreheatIfPossibleOnQueue()
        }

        private func cancelInFlightPreheatOnQueue(requeueActiveWord: Bool, clearQueue: Bool) {
            let interruptedWord = activePreheatWord
            let hadActivePreheat = activePreheatOpID != 0
            activePreheatOpID = 0
            activePreheatWord = nil
            activePreheatCacheKey = nil
            promotedPreheatTarget = nil
            pendingPreheatSamples.removeAll(keepingCapacity: false)
            pendingPreheatSampleRate = 0

            if clearQueue {
                pendingPreheatWords.removeAll(keepingCapacity: false)
            } else if requeueActiveWord, let interruptedWord {
                pendingPreheatWords.insert(interruptedWord, at: 0)
            }

            if hadActivePreheat {
                stopBufferSynthesizerIfBusyOnQueue()
            }
        }

        // MARK: - Speak

        func enqueueSpeak(
            text: String,
            rate: Float,
            token: UInt64,
            forceDirectFallback: Bool,
            resetDirectSynthesizer: Bool
        ) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }

                let useDirectFallback = forceDirectFallback
                    || resetDirectSynthesizer
                    || preferDirectSpeakFallback

                if useDirectFallback {
                    stopActivePlaybackOnQueue(
                        stopAudioEngine: true,
                        clearPreheatQueue: false,
                        cancelInFlightPreheat: true
                    )
                    startDirectSpeakOnQueue(
                        text: text,
                        rate: rate,
                        token: token,
                        resetSynthesizer: resetDirectSynthesizer
                    )
                    return
                }

                let voice = resolveVoiceOnQueue()
                guard isCurrent(token: token) else { return }

                let cacheKey = makeCacheKey(text: text, rate: rate, voice: voice)

                // Fast path 1: cache hit — never tear down an in-flight background preheat
                // `AVSpeechSynthesizer` (which only writes PCM off-hardware and would otherwise
                // incur a synchronous XPC `stopSpeaking` stall before playback can begin).
                if let cachedBuffer = lookupCachedClipOnQueue(forKey: cacheKey) {
                    stopActivePlaybackOnQueue(
                        stopAudioEngine: false,
                        clearPreheatQueue: false,
                        cancelInFlightPreheat: false
                    )
                    playTrimmedBufferOnQueue(cachedBuffer, text: text, rate: rate, token: token)
                    return
                }

                // Fast path 2: the tapped word is already mid-synthesis in preheat — promote it
                // directly instead of aborting `speechsynthesisd` and restarting the same word.
                if activePreheatOpID != 0, activePreheatCacheKey == cacheKey {
                    stopActivePlaybackOnQueue(
                        stopAudioEngine: false,
                        clearPreheatQueue: false,
                        cancelInFlightPreheat: false
                    )
                    promotedPreheatTarget = PromotedPreheatTarget(
                        token: token,
                        cacheKey: cacheKey,
                        text: text,
                        rate: rate
                    )
                    configureAudioSessionOnQueue(mode: .playback)
                    let sampleRate = knownSampleRate ?? Self.sampleRate(from: voice) ?? 22_050.0
                    ensureAudioEngineRunningOnQueue(sampleRate: sampleRate, primeIfCold: false)
                    let fallbackDelay = hasCompletedSuccessfulWrite
                        ? warmSynthesisFallbackSeconds
                        : coldSynthesisFallbackSeconds
                    scheduleWriteFallbackOnQueue(
                        token: token,
                        text: text,
                        rate: rate,
                        delaySeconds: fallbackDelay,
                        allowGraceExtension: true
                    )
                    return
                }

                stopActivePlaybackOnQueue(
                    stopAudioEngine: false,
                    clearPreheatQueue: false,
                    cancelInFlightPreheat: true
                )
                synthesizeAndPlayOnQueue(
                    text: text,
                    rate: rate,
                    voice: voice,
                    cacheKey: cacheKey,
                    token: token
                )
            }
        }

        private func synthesizeAndPlayOnQueue(
            text: String,
            rate: Float,
            voice: AVSpeechSynthesisVoice?,
            cacheKey: String,
            token: UInt64
        ) {
            guard isCurrent(token: token) else { return }

            stopBufferSynthesizerIfBusyOnQueue()
            let synth = getOrCreateBufferSynthesizerOnQueue()

            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = rate
            utterance.pitchMultiplier = 1.0
            utterance.preUtteranceDelay = 0
            utterance.postUtteranceDelay = 0

            activeWriteToken = token
            pendingWriteSamples.removeAll(keepingCapacity: true)
            pendingWriteSampleRate = 0
            isBufferSynthesizerBusy = true
            trackBufferUtterance(
                utterance,
                kind: .interactive(token: token, cacheKey: cacheKey, text: text, rate: rate)
            )

            synth.write(utterance) { [weak self] buffer in
                guard let self, let pcm = buffer as? AVAudioPCMBuffer else { return }
                let frameCount = Int(pcm.frameLength)
                if frameCount == 0 {
                    self.queue.async { [self] in
                        self.finishWriteCollectionOnQueue(
                            token: token,
                            cacheKey: cacheKey,
                            text: text,
                            rate: rate
                        )
                    }
                    return
                }

                guard let extracted = Self.extractMonoFloatSamples(from: pcm) else { return }
                self.queue.async { [self] in
                    guard self.activeWriteToken == token, self.isCurrent(token: token) else { return }
                    if self.pendingWriteSampleRate == 0 {
                        self.pendingWriteSampleRate = extracted.sampleRate
                    }
                    self.pendingWriteSamples.append(contentsOf: extracted.samples)
                }
            }

            // Overlap CoreAudio session/engine activation (including any reconnect) with
            // out-of-process TTS synthesis BEFORE arming the write fallback clock so CoreAudio
            // wake-up time is never miscounted as a TTS synthesis stall.
            configureAudioSessionOnQueue(mode: .playback)
            let sampleRate = knownSampleRate ?? Self.sampleRate(from: voice) ?? 22_050.0
            ensureAudioEngineRunningOnQueue(sampleRate: sampleRate, primeIfCold: false)

            let fallbackDelay = hasCompletedSuccessfulWrite
                ? warmSynthesisFallbackSeconds
                : coldSynthesisFallbackSeconds
            scheduleWriteFallbackOnQueue(
                token: token,
                text: text,
                rate: rate,
                delaySeconds: fallbackDelay,
                allowGraceExtension: true
            )
        }

        private func scheduleWriteFallbackOnQueue(
            token: UInt64,
            text: String,
            rate: Float,
            delaySeconds: Double,
            allowGraceExtension: Bool
        ) {
            queue.asyncAfter(deadline: .now() + delaySeconds) { [weak self] in
                guard let self, self.isCurrent(token: token) else {
                    return
                }
                let isInteractiveWrite = self.activeWriteToken == token
                let isPromotedPreheat = self.promotedPreheatTarget?.token == token
                guard isInteractiveWrite || isPromotedPreheat else {
                    return
                }

                // If PCM chunks are already arriving from speechsynthesisd, grant one brief
                // grace window instead of aborting a nearly-complete synthesis to cold-boot direct speak.
                let hasArrivingSamples = isInteractiveWrite
                    ? !self.pendingWriteSamples.isEmpty
                    : !self.pendingPreheatSamples.isEmpty
                if allowGraceExtension && hasArrivingSamples {
                    self.scheduleWriteFallbackOnQueue(
                        token: token,
                        text: text,
                        rate: rate,
                        delaySeconds: self.synthesisGraceExtensionSeconds,
                        allowGraceExtension: false
                    )
                    return
                }

                if isPromotedPreheat {
                    self.cancelInFlightPreheatOnQueue(requeueActiveWord: false, clearQueue: false)
                } else {
                    self.activeWriteToken = 0
                    self.pendingWriteSamples.removeAll(keepingCapacity: false)
                    self.pendingWriteSampleRate = 0
                    self.stopBufferSynthesizerIfBusyOnQueue()
                }
                self.recordWriteFailureOnQueue()
                self.startDirectSpeakOnQueue(text: text, rate: rate, token: token, resetSynthesizer: false)
            }
        }

        private func finishWriteCollectionOnQueue(
            token: UInt64,
            cacheKey: String,
            text: String,
            rate: Float
        ) {
            guard activeWriteToken == token else { return }
            activeWriteToken = 0
            isBufferSynthesizerBusy = false

            let collectedSamples = pendingWriteSamples
            let sampleRate = pendingWriteSampleRate
            pendingWriteSamples.removeAll(keepingCapacity: false)
            pendingWriteSampleRate = 0

            guard isCurrent(token: token) else { return }

            guard let trimmedBuffer = buildTrimmedBuffer(samples: collectedSamples, sampleRate: sampleRate) else {
                recordWriteFailureOnQueue()
                startDirectSpeakOnQueue(text: text, rate: rate, token: token, resetSynthesizer: false)
                return
            }

            consecutiveWriteFailures = 0
            hasCompletedSuccessfulWrite = true
            knownSampleRate = sampleRate
            storeCachedClipOnQueue(trimmedBuffer, forKey: cacheKey)
            playTrimmedBufferOnQueue(trimmedBuffer, text: text, rate: rate, token: token)
        }

        private func recordWriteFailureOnQueue() {
            consecutiveWriteFailures += 1
            if consecutiveWriteFailures >= 2 {
                preferDirectSpeakFallback = true
            }
        }

        private func playTrimmedBufferOnQueue(
            _ buffer: AVReadOnlyAudioPCMBuffer,
            text: String,
            rate: Float,
            token: UInt64
        ) {
            guard isCurrent(token: token), buffer.frameLength > 0 else { return }

            configureAudioSessionOnQueue(mode: .playback)

            do {
                let (audioEngine, playerNode) = try prepareAudioEngineOnQueue(for: buffer.format)
                guard isCurrent(token: token) else { return }

                if !audioEngine.isRunning {
                    audioEngine.prepare()
                    try audioEngine.start()
                }

                if playerNode.isPlaying {
                    playerNode.stop()
                }
                playerNode.volume = resolvedPlaybackVolumeOnQueue()
                activePlaybackToken = token

                let duration = Double(buffer.frameLength) / buffer.format.sampleRate
                let outputLatency = AVAudioSession.sharedInstance().outputLatency
                let expectedDuration = duration + max(0, outputLatency)

                playerNode.scheduleBuffer(
                    buffer,
                    atTime: nil,
                    options: [],
                    completionCallbackType: .dataPlayedBack
                ) { [weak self] in
                    guard let self else { return }
                    self.queue.async { [self] in
                        guard self.activePlaybackToken == token else { return }
                        self.activePlaybackToken = 0
                        if let currentPlayer = self.playerNode, currentPlayer.isPlaying {
                            currentPlayer.stop()
                        }
                        guard self.isCurrent(token: token) else { return }
                        Task { @MainActor [weak owner = self.owner] in
                            owner?.handleUtteranceEnded(token: token, finishedNaturally: true)
                        }
                        self.resumePreheatIfPossibleOnQueue()
                    }
                }

                try playerNode.playAudio()

                Task { @MainActor [weak owner = self.owner] in
                    owner?.handleTrimmedPlaybackStarted(
                        token: token,
                        expectedDurationSeconds: expectedDuration
                    )
                }
            } catch {
                activePlaybackToken = 0
                resetAudioEngineOnQueue()
                startDirectSpeakOnQueue(text: text, rate: rate, token: token, resetSynthesizer: false)
            }
        }

        private func startDirectSpeakOnQueue(
            text: String,
            rate: Float,
            token: UInt64,
            resetSynthesizer: Bool
        ) {
            guard isCurrent(token: token) else { return }

            // Stop AVAudioEngine before reconfiguring AVAudioSession or running direct
            // AVSpeechSynthesizer playback so the two CoreAudio render paths never contend.
            stopAudioEngineOnQueue()

            if resetSynthesizer {
                resetDirectSynthesizerOnQueue()
                audioSessionMode = .inactive
            }

            configureAudioSessionOnQueue(mode: .playback)
            let activeSynthesizer = getOrCreateDirectSynthesizerOnQueue()
            if !resetSynthesizer, activeSynthesizer.isSpeaking || activeSynthesizer.isPaused {
                activeSynthesizer.stopSpeaking(at: .immediate)
            }

            guard isCurrent(token: token) else { return }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = resolveVoiceOnQueue()
            utterance.volume = resolvedPlaybackVolumeOnQueue()
            utterance.rate = rate
            utterance.pitchMultiplier = 1.0
            utterance.preUtteranceDelay = 0
            utterance.postUtteranceDelay = 0

            guard isCurrent(token: token) else { return }
            activeDirectSpeakToken = token
            trackUtterance(utterance, token: token)
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleFallbackDirectSpeakQueued(token: token)
            }
            activeSynthesizer.speak(utterance)
        }

        // MARK: - Stop & Recovery

        func enqueueStopPlayback(token: UInt64, deactivateSession: Bool) {
            queue.async { [self] in
                stopActivePlaybackOnQueue(
                    stopAudioEngine: deactivateSession,
                    clearPreheatQueue: true,
                    cancelInFlightPreheat: true
                )
                if deactivateSession, isCurrent(token: token) {
                    deactivateAudioSessionOnQueue(expectedMode: nil)
                }
            }
        }

        func enqueueStopWarmUpIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                stopActivePlaybackOnQueue(
                    stopAudioEngine: true,
                    clearPreheatQueue: true,
                    cancelInFlightPreheat: true
                )
            }
        }

        func enqueueRecoverFromTimeoutIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                stopActivePlaybackOnQueue(
                    stopAudioEngine: true,
                    clearPreheatQueue: true,
                    cancelInFlightPreheat: true
                )
                resetDirectSynthesizerOnQueue()
            }
        }

        func enqueueResetDirectSynthesizerIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                resetDirectSynthesizerOnQueue()
            }
        }

        func enqueueDeactivateAudioSession(
            expectedMode: AudioSessionMode?,
            matchingToken token: UInt64,
            matchingPrepareGeneration prepareGeneration: UInt64
        ) {
            queue.async { [self] in
                guard isCurrent(token: token),
                      isCurrentPrepareGeneration(prepareGeneration) else {
                    return
                }
                cancelInFlightPreheatOnQueue(requeueActiveWord: false, clearQueue: true)
                stopAudioEngineOnQueue()
                deactivateAudioSessionOnQueue(expectedMode: expectedMode)
            }
        }

        private func stopActivePlaybackOnQueue(
            stopAudioEngine: Bool,
            clearPreheatQueue: Bool,
            cancelInFlightPreheat: Bool = true
        ) {
            let hadActiveWrite = activeWriteToken != 0 || warmUpToken != 0
            activeWriteToken = 0
            activePlaybackToken = 0
            activeDirectSpeakToken = 0
            warmUpToken = 0
            warmUpHALPrimeID &+= 1
            promotedPreheatTarget = nil
            pendingWriteSamples.removeAll(keepingCapacity: false)
            pendingWriteSampleRate = 0

            if cancelInFlightPreheat || clearPreheatQueue {
                cancelInFlightPreheatOnQueue(
                    requeueActiveWord: !clearPreheatQueue,
                    clearQueue: clearPreheatQueue
                )
            }

            if stopAudioEngine {
                stopAudioEngineOnQueue()
            } else if let playerNode, playerNode.isPlaying {
                playerNode.stop()
            }
            if hadActiveWrite {
                stopBufferSynthesizerIfBusyOnQueue()
            }
            if let directSynthesizer, directSynthesizer.isSpeaking || directSynthesizer.isPaused {
                directSynthesizer.stopSpeaking(at: .immediate)
            }
        }

        private func stopBufferSynthesizerIfBusyOnQueue() {
            guard isBufferSynthesizerBusy, let existing = bufferSynthesizer else { return }
            isBufferSynthesizerBusy = false
            // Drop the aborted synthesizer instead of synchronously issuing `write()` right after
            // `stopSpeaking(at: .immediate)` on the same instance, which can stall `speechsynthesisd`.
            existing.delegate = nil
            existing.stopSpeaking(at: .immediate)
            bufferSynthesizer = nil
            stateLock.withLock { state in
                state.trackedBufferUtterances.removeAll()
            }
        }

        private func stopAudioEngineOnQueue() {
            playerNode?.stop()
            if let audioEngine, audioEngine.isRunning {
                audioEngine.stop()
            }
        }

        private func resetAudioEngineOnQueue() {
            if let engineConfigObserver {
                NotificationCenter.default.removeObserver(engineConfigObserver)
                self.engineConfigObserver = nil
            }
            playerNode?.stop()
            if let audioEngine {
                if audioEngine.isRunning {
                    audioEngine.stop()
                }
                audioEngine.reset()
            }
            audioEngine = nil
            playerNode = nil
            connectedEngineFormat = nil
            audioEngineNeedsReconnect = true
        }

        // MARK: - PCM Extraction, Trimming & Bounded LRU Cache

        private static func extractMonoFloatSamples(
            from buffer: AVAudioPCMBuffer
        ) -> (samples: [Float], sampleRate: Double)? {
            let frameCount = Int(buffer.frameLength)
            let channelCount = Int(buffer.format.channelCount)
            let sampleRate = buffer.format.sampleRate
            guard frameCount > 0, channelCount > 0, sampleRate > 0 else { return nil }

            var mono = [Float](repeating: 0, count: frameCount)
            let invChannels = 1.0 / Float(channelCount)

            switch buffer.format.commonFormat {
            case .pcmFormatFloat32:
                guard let channelData = buffer.floatChannelData else { return nil }
                if channelCount == 1 {
                    return (Array(UnsafeBufferPointer(start: channelData[0], count: frameCount)), sampleRate)
                }
                if buffer.format.isInterleaved {
                    let interleaved = channelData[0]
                    mono.withUnsafeMutableBufferPointer { dst in
                        guard let dstBase = dst.baseAddress else { return }
                        for i in 0..<frameCount {
                            var sum: Float = 0
                            let base = i * channelCount
                            for ch in 0..<channelCount {
                                sum += interleaved[base + ch]
                            }
                            dstBase[i] = sum * invChannels
                        }
                    }
                } else {
                    mono.withUnsafeMutableBufferPointer { dst in
                        guard let dstBase = dst.baseAddress else { return }
                        for i in 0..<frameCount {
                            var sum: Float = 0
                            for ch in 0..<channelCount {
                                sum += channelData[ch][i]
                            }
                            dstBase[i] = sum * invChannels
                        }
                    }
                }

            case .pcmFormatInt16:
                guard let channelData = buffer.int16ChannelData else { return nil }
                let scale: Float = 1.0 / 32768.0
                if buffer.format.isInterleaved {
                    let interleaved = channelData[0]
                    for i in 0..<frameCount {
                        var sum: Float = 0
                        let base = i * channelCount
                        for ch in 0..<channelCount {
                            sum += Float(interleaved[base + ch]) * scale
                        }
                        mono[i] = sum * invChannels
                    }
                } else {
                    for i in 0..<frameCount {
                        var sum: Float = 0
                        for ch in 0..<channelCount {
                            sum += Float(channelData[ch][i]) * scale
                        }
                        mono[i] = sum * invChannels
                    }
                }

            case .pcmFormatInt32:
                guard let channelData = buffer.int32ChannelData else { return nil }
                let scale: Float = 1.0 / 2_147_483_648.0
                if buffer.format.isInterleaved {
                    let interleaved = channelData[0]
                    for i in 0..<frameCount {
                        var sum: Float = 0
                        let base = i * channelCount
                        for ch in 0..<channelCount {
                            sum += Float(interleaved[base + ch]) * scale
                        }
                        mono[i] = sum * invChannels
                    }
                } else {
                    for i in 0..<frameCount {
                        var sum: Float = 0
                        for ch in 0..<channelCount {
                            sum += Float(channelData[ch][i]) * scale
                        }
                        mono[i] = sum * invChannels
                    }
                }

            default:
                return nil
            }

            return (mono, sampleRate)
        }

        private func buildTrimmedBuffer(samples: [Float], sampleRate: Double) -> AVReadOnlyAudioPCMBuffer? {
            let totalFrames = samples.count
            guard totalFrames > 0, sampleRate > 0 else { return nil }

            let threshold = silenceAmplitudeThreshold
            return samples.withUnsafeBufferPointer { source in
                guard let base = source.baseAddress else { return nil }

                var firstAudible = 0
                while firstAudible < totalFrames {
                    let value = base[firstAudible]
                    if value.isFinite && abs(value) >= threshold {
                        break
                    }
                    firstAudible += 1
                }
                guard firstAudible < totalFrames else { return nil }

                var lastAudible = totalFrames - 1
                while lastAudible > firstAudible {
                    let value = base[lastAudible]
                    if value.isFinite && abs(value) >= threshold {
                        break
                    }
                    lastAudible -= 1
                }

                let leadPad = Int((sampleRate * leadingPadSeconds).rounded())
                let trailPad = Int((sampleRate * trailingPadSeconds).rounded())
                let startFrame = max(0, firstAudible - leadPad)
                let endFrame = min(totalFrames - 1, lastAudible + trailPad)
                let trimmedCount = endFrame - startFrame + 1
                guard trimmedCount > 0, let format = Self.makeMonoFloatFormat(sampleRate: sampleRate) else {
                    return nil
                }

                return try? AVReadOnlyAudioPCMBuffer(format: format, frameCapacity: trimmedCount) { bufferList in
                    guard let rawData = bufferList.pointee.mBuffers.mData else {
                        throw BufferInitializationError.missingChannelData
                    }
                    let destination = rawData.bindMemory(to: Float.self, capacity: trimmedCount)
                    let sliceBase = base.advanced(by: startFrame)
                    for i in 0..<trimmedCount {
                        let sample = sliceBase[i]
                        destination[i] = sample.isFinite ? min(1.0, max(-1.0, sample)) : 0.0
                    }

                    // Apply short linear fade-in/fade-out edges to prevent click/pop or DC discontinuity.
                    if startFrame > 0 {
                        let fadeInFrames = min(trimmedCount / 4, Int((sampleRate * fadeInSeconds).rounded()))
                        if fadeInFrames > 1 {
                            let invFadeIn = 1.0 / Float(fadeInFrames)
                            for i in 0..<fadeInFrames {
                                destination[i] *= Float(i) * invFadeIn
                            }
                        }
                    }

                    let fadeFrames = min(trimmedCount, Int((sampleRate * fadeOutSeconds).rounded()))
                    if fadeFrames > 1 {
                        let fadeStart = trimmedCount - fadeFrames
                        let invFadeOut = 1.0 / Float(fadeFrames)
                        for i in 0..<fadeFrames {
                            destination[fadeStart + i] *= Float(fadeFrames - i) * invFadeOut
                        }
                    }

                    bufferList.pointee.mBuffers.mDataByteSize = UInt32(trimmedCount * MemoryLayout<Float>.size)
                }
            }
        }

        private func makeCacheKey(text: String, rate: Float, voice: AVSpeechSynthesisVoice?) -> String {
            let voiceID = voice?.identifier ?? "default"
            let rateBucket = Int((rate * 1000).rounded())
            return "\(voiceID)|\(rateBucket)|\(text)"
        }

        private func lookupCachedClipOnQueue(forKey key: String) -> AVReadOnlyAudioPCMBuffer? {
            guard var entry = clipCache[key] else { return nil }
            cacheAccessClock &+= 1
            entry.lastAccessTick = cacheAccessClock
            clipCache[key] = entry
            return entry.buffer
        }

        private func storeCachedClipOnQueue(_ buffer: AVReadOnlyAudioPCMBuffer, forKey key: String) {
            if let existing = clipCache.removeValue(forKey: key) {
                totalCachedFrames -= existing.buffer.frameLength
            }

            cacheAccessClock &+= 1
            clipCache[key] = CachedClip(buffer: buffer, lastAccessTick: cacheAccessClock)
            totalCachedFrames += buffer.frameLength

            while clipCache.count > maxCachedClips || totalCachedFrames > maxCachedFrames {
                guard let oldestKey = clipCache.min(by: { $0.value.lastAccessTick < $1.value.lastAccessTick })?.key,
                      let removed = clipCache.removeValue(forKey: oldestKey) else {
                    break
                }
                totalCachedFrames = max(0, totalCachedFrames - removed.buffer.frameLength)
            }
        }

        private func clearClipCacheOnQueue() {
            clipCache.removeAll(keepingCapacity: false)
            totalCachedFrames = 0
        }

        // MARK: - AVAudioEngine, Synthesizers & Audio Session

        private func prepareAudioEngineOnQueue(
            for format: AVAudioFormat
        ) throws -> (AVAudioEngine, AVAudioPlayerNode) {
            let engine: AVAudioEngine
            let player: AVAudioPlayerNode

            if let existingEngine = audioEngine, let existingPlayer = playerNode {
                engine = existingEngine
                player = existingPlayer
            } else {
                let newEngine = AVAudioEngine()
                let newPlayer = AVAudioPlayerNode()
                newEngine.attach(newPlayer)
                audioEngine = newEngine
                playerNode = newPlayer
                audioEngineNeedsReconnect = true
                registerEngineConfigObserverOnQueue(for: newEngine)
                engine = newEngine
                player = newPlayer
            }

            if audioEngineNeedsReconnect || connectedEngineFormat != format {
                player.stop()
                if engine.isRunning {
                    engine.stop()
                }
                if connectedEngineFormat != nil {
                    engine.disconnectNodeOutput(player)
                }
                try engine.connectNode(player, to: engine.mainMixerNode, format: format)
                connectedEngineFormat = format
                audioEngineNeedsReconnect = false
            }

            return (engine, player)
        }

        private func registerEngineConfigObserverOnQueue(for engine: AVAudioEngine) {
            if let engineConfigObserver {
                NotificationCenter.default.removeObserver(engineConfigObserver)
            }
            engineConfigObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.queue.async { [self] in
                    guard let currentEngine = self.audioEngine, !currentEngine.isRunning else {
                        return
                    }
                    let interruptedToken = self.activePlaybackToken
                    self.activePlaybackToken = 0
                    self.audioEngineNeedsReconnect = true
                    self.connectedEngineFormat = nil
                    self.stopAudioEngineOnQueue()
                    if interruptedToken != 0, self.isCurrent(token: interruptedToken) {
                        Task { @MainActor [weak owner = self.owner] in
                            owner?.handleUtteranceEnded(token: interruptedToken, finishedNaturally: false)
                        }
                    }
                }
            }
        }

        private static func makeMonoFloatFormat(sampleRate: Double) -> AVAudioFormat? {
            guard sampleRate > 0 else { return nil }
            return AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
            )
        }

        private static func makeSilentBuffer(
            format: AVAudioFormat,
            frameCount: Int
        ) -> AVReadOnlyAudioPCMBuffer? {
            guard frameCount > 0 else { return nil }
            return try? AVReadOnlyAudioPCMBuffer(format: format, frameCapacity: frameCount) { bufferList in
                guard let rawData = bufferList.pointee.mBuffers.mData else {
                    throw BufferInitializationError.missingChannelData
                }
                rawData.initializeMemory(as: Float.self, repeating: 0, count: frameCount)
                bufferList.pointee.mBuffers.mDataByteSize = UInt32(frameCount * MemoryLayout<Float>.size)
            }
        }

        private static func sampleRate(from voice: AVSpeechSynthesisVoice?) -> Double? {
            guard let raw = voice?.audioFileSettings[AVSampleRateKey] else { return nil }
            if let value = raw as? Double, value > 0 { return value }
            if let number = raw as? NSNumber, number.doubleValue > 0 { return number.doubleValue }
            return nil
        }

        @discardableResult
        private func ensureAudioEngineRunningOnQueue(
            sampleRate: Double,
            primeIfCold: Bool
        ) -> Bool {
            guard let format = Self.makeMonoFloatFormat(sampleRate: sampleRate) else {
                return false
            }

            do {
                let (audioEngine, playerNode) = try prepareAudioEngineOnQueue(for: format)
                let wasRunning = audioEngine.isRunning
                if !wasRunning {
                    audioEngine.prepare()
                    try audioEngine.start()
                }
                if primeIfCold && !wasRunning && activePlaybackToken == 0,
                   let silentBuffer = Self.makeSilentBuffer(format: format, frameCount: 32) {
                    if playerNode.isPlaying {
                        playerNode.stop()
                    }
                    playerNode.volume = 0.0
                    playerNode.scheduleBuffer(
                        silentBuffer,
                        atTime: nil,
                        options: [],
                        completionCallbackType: .dataPlayedBack
                    ) { [weak self] in
                        guard let self else { return }
                        self.queue.async { [self] in
                            guard self.activePlaybackToken == 0,
                                  let currentPlayer = self.playerNode,
                                  currentPlayer.isPlaying else {
                                return
                            }
                            currentPlayer.stop()
                        }
                    }
                    try playerNode.playAudio()
                }
                return true
            } catch {
                resetAudioEngineOnQueue()
                return false
            }
        }

        private func getOrCreateBufferSynthesizerOnQueue() -> AVSpeechSynthesizer {
            if let bufferSynthesizer {
                return bufferSynthesizer
            }
            let created = AVSpeechSynthesizer()
            created.usesApplicationAudioSession = true
            created.delegate = self
            bufferSynthesizer = created
            return created
        }

        private func getOrCreateDirectSynthesizerOnQueue() -> AVSpeechSynthesizer {
            if let directSynthesizer {
                return directSynthesizer
            }
            let created = AVSpeechSynthesizer()
            created.usesApplicationAudioSession = true
            created.delegate = self
            directSynthesizer = created
            return created
        }

        private func resetDirectSynthesizerOnQueue() {
            activeDirectSpeakToken = 0
            if let existing = directSynthesizer {
                existing.delegate = nil
                if existing.isSpeaking || existing.isPaused {
                    existing.stopSpeaking(at: .immediate)
                }
                directSynthesizer = nil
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

            let deactivationObserver = center.addObserver(
                forName: AVAudioSession.didBecomeInactiveNotification,
                object: session,
                queue: nil
            ) { [weak self] notification in
                guard let self else { return }
                if let context = notification.userInfo?[AVAudioSession.deactivationContextKey]
                    as? AVAudioSession.DeactivationContext,
                   context.source != .system {
                    return
                }
                self.queue.async { [self] in
                    let interruptedToken = self.activePlaybackToken
                    self.audioSessionMode = .inactive
                    self.stopActivePlaybackOnQueue(stopAudioEngine: true, clearPreheatQueue: true)
                    if interruptedToken != 0, self.isCurrent(token: interruptedToken) {
                        Task { @MainActor [weak owner = self.owner] in
                            owner?.handleUtteranceEnded(token: interruptedToken, finishedNaturally: false)
                        }
                    }
                }
            }

            let mediaResetObserver = center.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: session,
                queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.queue.async { [self] in
                    let interruptedToken = self.activePlaybackToken
                    self.audioSessionMode = .inactive
                    self.stopActivePlaybackOnQueue(stopAudioEngine: true, clearPreheatQueue: true)
                    self.resetAudioEngineOnQueue()
                    self.resetDirectSynthesizerOnQueue()
                    self.bufferSynthesizer?.delegate = nil
                    self.bufferSynthesizer = nil
                    self.isBufferSynthesizerBusy = false
                    self.clearClipCacheOnQueue()
                    self.knownSampleRate = nil
                    self.consecutiveWriteFailures = 0
                    self.hasCompletedSuccessfulWrite = false
                    self.preferDirectSpeakFallback = false
                    self.stateLock.withLock { state in
                        state.trackedBufferUtterances.removeAll()
                    }
                    if interruptedToken != 0, self.isCurrent(token: interruptedToken) {
                        Task { @MainActor [weak owner = self.owner] in
                            owner?.handleUtteranceEnded(token: interruptedToken, finishedNaturally: false)
                        }
                    }
                }
            }

            sessionObservers = [deactivationObserver, mediaResetObserver]
        }

        private func resolvedPlaybackVolumeOnQueue() -> Float {
            AVAudioSession.sharedInstance().isOtherAudioPlaying
                ? mixedPlaybackVolume
                : standardPlaybackVolume
        }

        private func configureAudioSessionOnQueue(mode: AudioSessionMode) {
            registerAudioSessionObserversIfNeededOnQueue()
            guard mode != .inactive, audioSessionMode != mode else { return }
            if audioSessionMode != .inactive {
                // Both `.warmUp` and `.playback` share the same non-ducking `.mixWithOthers`
                // session configuration, so switching modes requires no CoreAudio reconfiguration.
                audioSessionMode = mode
                return
            }
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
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

        // MARK: - Direct Fallback Utterance Tracking & Delegate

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

        private func trackBufferUtterance(_ utterance: AVSpeechUtterance, kind: BufferUtteranceKind) {
            let utteranceID = ObjectIdentifier(utterance)
            let ref = UtteranceRef(utterance: utterance)
            stateLock.withLock { state in
                state.trackedBufferUtterances[utteranceID] = (kind, ref)
                if state.trackedBufferUtterances.count > 8 {
                    state.trackedBufferUtterances = [utteranceID: (kind, ref)]
                }
            }
        }

        private func removeBufferUtterance(for utterance: AVSpeechUtterance) -> BufferUtteranceKind? {
            let utteranceID = ObjectIdentifier(utterance)
            return stateLock.withLock { state in
                state.trackedBufferUtterances.removeValue(forKey: utteranceID)?.kind
            }
        }

        func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didFinish utterance: AVSpeechUtterance
        ) {
            if let bufferKind = removeBufferUtterance(for: utterance) {
                // Backup completion path if a voice finishes `write(_:toBufferCallback:)`
                // without emitting a zero-length sentinel buffer (e.g., 1-frame Float32 tail).
                queue.asyncAfter(deadline: .now() + didFinishBackupDelaySeconds) { [weak self] in
                    guard let self else { return }
                    switch bufferKind {
                    case .warmUp(let token):
                        self.finishWarmUpWriteOnQueue(token: token, voice: self.resolveVoiceOnQueue())
                    case .interactive(let token, let cacheKey, let text, let rate):
                        self.finishWriteCollectionOnQueue(
                            token: token,
                            cacheKey: cacheKey,
                            text: text,
                            rate: rate
                        )
                    case .preheat(let opID, let generation, let cacheKey):
                        self.finishPreheatWriteOnQueue(
                            opID: opID,
                            generation: generation,
                            cacheKey: cacheKey
                        )
                    }
                }
                return
            }

            guard let token = token(for: utterance, removing: true) else { return }
            queue.async { [self] in
                if self.activeDirectSpeakToken == token {
                    self.activeDirectSpeakToken = 0
                    self.resumePreheatIfPossibleOnQueue()
                }
            }
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleUtteranceEnded(token: token, finishedNaturally: true)
            }
        }

        func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didCancel utterance: AVSpeechUtterance
        ) {
            if removeBufferUtterance(for: utterance) != nil {
                return
            }
            guard let token = token(for: utterance, removing: true) else { return }
            queue.async { [self] in
                if self.activeDirectSpeakToken == token {
                    self.activeDirectSpeakToken = 0
                    self.resumePreheatIfPossibleOnQueue()
                }
            }
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleUtteranceEnded(token: token, finishedNaturally: false)
            }
        }
    }
}
