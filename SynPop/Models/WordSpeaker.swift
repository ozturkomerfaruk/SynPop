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
    private let idleAudioSessionDeactivationSeconds: Double = 8.0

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

    /// Primes the voice catalog and AVSpeechSynthesizer render pipeline silently during app launch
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
        engine.markLatestToken(stopToken)
        finishActiveUtterance(matching: nil, finishedNaturally: false, sessionAction: .keepActive)
        engine.enqueueStopPlayback(token: stopToken, deactivateSession: true)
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
        scheduleStartWatchdog(for: retryToken)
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
        engine.markLatestToken(cancelToken)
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
                self.engine.enqueueStopIfCurrent(token: token)
            } else {
                self.engine.enqueueRecoverFromTimeoutIfCurrent(token: token)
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

    private func handleFallbackDirectSpeakQueued(token: UInt64) {
        guard !isWarmingUp,
              hasActiveUtterance,
              activeUtteranceToken == token,
              !hasStartedActiveUtterance else {
            return
        }
        // Reset the start watchdog cleanly when falling back from `write()` to direct `speak()`.
        scheduleStartWatchdog(for: token)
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

        let action: SessionEndAction = isWarmingUp ? .keepActive : .scheduleIdleDeactivation
        finishActiveUtterance(
            matching: token,
            finishedNaturally: finishedNaturally,
            sessionAction: action
        )
    }

    // MARK: - Off-Main-Thread Trimmed-PCM & Fallback Speech Engine

    private nonisolated final class Engine: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        private struct UtteranceRef: @unchecked Sendable {
            let utterance: AVSpeechUtterance
        }

        private struct SharedState {
            var latestToken: UInt64 = 0
            var trackedUtterances: [ObjectIdentifier: (token: UInt64, ref: UtteranceRef)] = [:]
        }

        private struct CachedClip {
            let buffer: AVAudioPCMBuffer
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
        private let fadeOutSeconds: Double = 0.008
        private let synthesisFallbackSeconds: Double = 0.50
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
        private var audioEngineNeedsReconnect = true
        private var preferredVoice: AVSpeechSynthesisVoice?
        private var hasResolvedVoice = false
        private var audioSessionMode: AudioSessionMode = .inactive
        private var sessionObservers: [NSObjectProtocol] = []
        private var engineConfigObserver: NSObjectProtocol?

        private var activeWriteToken: UInt64 = 0
        private var activePlaybackToken: UInt64 = 0
        private var pendingWriteSamples: [Float] = []
        private var pendingWriteSampleRate: Double = 0
        private var consecutiveWriteFailures = 0
        private var preferDirectSpeakFallback = false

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

        private func isCurrent(token: UInt64) -> Bool {
            stateLock.withLock { state in
                state.latestToken == token
            }
        }

        // MARK: - Warm Up

        func enqueueWarmUp(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                let voice = resolveVoiceOnQueue()
                guard isCurrent(token: token) else { return }

                // Warm speechsynthesisd + the voice asset via `write`, then prime AVAudioEngine
                // and CoreAudio HAL with a 32-frame silent buffer under `.mixWithOthers` so
                // launch never ducks background music while eliminating tap #1 cold-start delay.
                let synth = getOrCreateBufferSynthesizerOnQueue()
                let utterance = AVSpeechUtterance(string: "a")
                utterance.voice = voice
                utterance.rate = AVSpeechUtteranceMaximumSpeechRate
                utterance.pitchMultiplier = 1.0
                utterance.preUtteranceDelay = 0
                utterance.postUtteranceDelay = 0

                activeWriteToken = token
                pendingWriteSamples.removeAll(keepingCapacity: true)
                pendingWriteSampleRate = 0

                synth.write(utterance) { [weak self] buffer in
                    guard let self, let pcm = buffer as? AVAudioPCMBuffer else { return }
                    let frameCount = Int(pcm.frameLength)
                    if frameCount == 0 {
                        self.queue.async { [self] in
                            guard self.activeWriteToken == token else { return }
                            self.activeWriteToken = 0
                            let producedAudio = !self.pendingWriteSamples.isEmpty
                            let sampleRate = self.pendingWriteSampleRate
                            self.pendingWriteSamples.removeAll(keepingCapacity: false)
                            self.pendingWriteSampleRate = 0

                            guard self.isCurrent(token: token) else { return }
                            if producedAudio, sampleRate > 0 {
                                self.consecutiveWriteFailures = 0
                                self.preferDirectSpeakFallback = false
                                self.primeAudioEngineSilentlyOnQueue(sampleRate: sampleRate, token: token)
                            } else {
                                // Voice did not emit PCM buffers; fall back to direct speak warm-up.
                                self.preferDirectSpeakFallback = true
                                self.startDirectWarmUpOnQueue(token: token, voice: voice)
                            }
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
            }
        }

        private func primeAudioEngineSilentlyOnQueue(sampleRate: Double, token: UInt64) {
            guard isCurrent(token: token) else { return }
            guard let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
            ),
            let silentBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32) else {
                notifyWarmUpFinishedOnMain(token: token)
                return
            }

            silentBuffer.frameLength = 32
            if let channelData = silentBuffer.floatChannelData?[0] {
                channelData.initialize(repeating: 0, count: 32)
            }

            // Use `.mixWithOthers` so priming CoreAudio HAL + AVAudioEngine during Splash
            // never ducks background music while eliminating the ~500ms cold-start hit on tap #1.
            configureAudioSessionOnQueue(mode: .warmUp)

            do {
                let (audioEngine, playerNode) = try prepareAudioEngineOnQueue(for: format)
                guard isCurrent(token: token) else { return }
                audioEngine.prepare()
                if !audioEngine.isRunning {
                    try audioEngine.start()
                }

                playerNode.stop()
                playerNode.volume = 0.0
                activePlaybackToken = token

                playerNode.scheduleBuffer(
                    silentBuffer,
                    at: nil,
                    options: [],
                    completionCallbackType: .dataPlayedBack
                ) { [weak self] _ in
                    guard let self else { return }
                    self.queue.async { [self] in
                        guard self.activePlaybackToken == token else { return }
                        self.activePlaybackToken = 0
                        self.stopAudioEngineOnQueue()
                        guard self.isCurrent(token: token) else { return }
                        self.notifyWarmUpFinishedOnMain(token: token)
                    }
                }

                try playerNode.playAudio()
            } catch {
                activePlaybackToken = 0
                resetAudioEngineOnQueue()
                notifyWarmUpFinishedOnMain(token: token)
            }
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

                stopActivePlaybackOnQueue(stopAudioEngine: false)

                if forceDirectFallback || resetDirectSynthesizer || preferDirectSpeakFallback {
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
                if let cachedBuffer = lookupCachedClipOnQueue(forKey: cacheKey) {
                    playTrimmedBufferOnQueue(cachedBuffer, text: text, rate: rate, token: token)
                    return
                }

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

            let synth = getOrCreateBufferSynthesizerOnQueue()
            if synth.isSpeaking || synth.isPaused {
                synth.stopSpeaking(at: .immediate)
            }

            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = rate
            utterance.pitchMultiplier = 1.0
            utterance.preUtteranceDelay = 0
            utterance.postUtteranceDelay = 0

            activeWriteToken = token
            pendingWriteSamples.removeAll(keepingCapacity: true)
            pendingWriteSampleRate = 0

            // Guard against voices that stall in `write(_:toBufferCallback:)`.
            let fallbackDelay = synthesisFallbackSeconds
            queue.asyncAfter(deadline: .now() + fallbackDelay) { [weak self] in
                guard let self,
                      self.activeWriteToken == token,
                      self.isCurrent(token: token) else {
                    return
                }
                self.activeWriteToken = 0
                self.pendingWriteSamples.removeAll(keepingCapacity: false)
                self.pendingWriteSampleRate = 0
                if let bufferSynth = self.bufferSynthesizer, bufferSynth.isSpeaking || bufferSynth.isPaused {
                    bufferSynth.stopSpeaking(at: .immediate)
                }
                self.recordWriteFailureOnQueue()
                self.startDirectSpeakOnQueue(text: text, rate: rate, token: token, resetSynthesizer: false)
            }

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

            // Overlap CoreAudio session/engine activation with out-of-process TTS synthesis
            // so the audio hardware is already running by the time PCM chunks finish arriving.
            configureAudioSessionOnQueue(mode: .playback)
            if let audioEngine, !audioEngineNeedsReconnect, !audioEngine.isRunning {
                audioEngine.prepare()
                try? audioEngine.start()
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
            _ buffer: AVAudioPCMBuffer,
            text: String,
            rate: Float,
            token: UInt64
        ) {
            guard isCurrent(token: token) else { return }

            configureAudioSessionOnQueue(mode: .playback)

            do {
                let (audioEngine, playerNode) = try prepareAudioEngineOnQueue(for: buffer.format)
                guard isCurrent(token: token) else { return }

                if !audioEngine.isRunning {
                    try audioEngine.start()
                }

                playerNode.stop()
                playerNode.volume = resolvedPlaybackVolumeOnQueue()
                activePlaybackToken = token

                let duration = Double(buffer.frameLength) / buffer.format.sampleRate
                let outputLatency = AVAudioSession.sharedInstance().outputLatency
                let expectedDuration = duration + max(0, outputLatency)

                playerNode.scheduleBuffer(
                    buffer,
                    at: nil,
                    options: [],
                    completionCallbackType: .dataPlayedBack
                ) { [weak self] _ in
                    guard let self else { return }
                    self.queue.async { [self] in
                        guard self.activePlaybackToken == token else { return }
                        self.activePlaybackToken = 0
                        guard self.isCurrent(token: token) else { return }
                        Task { @MainActor [weak owner = self.owner] in
                            owner?.handleUtteranceEnded(token: token, finishedNaturally: true)
                        }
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
            trackUtterance(utterance, token: token)
            Task { @MainActor [weak owner = self.owner] in
                owner?.handleFallbackDirectSpeakQueued(token: token)
            }
            activeSynthesizer.speak(utterance)
        }

        // MARK: - Stop & Recovery

        func enqueueStopPlayback(token: UInt64, deactivateSession: Bool) {
            queue.async { [self] in
                stopActivePlaybackOnQueue(stopAudioEngine: deactivateSession)
                if deactivateSession, isCurrent(token: token) {
                    deactivateAudioSessionOnQueue(expectedMode: nil)
                }
            }
        }

        func enqueueStopIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                stopActivePlaybackOnQueue(stopAudioEngine: false)
            }
        }

        func enqueueRecoverFromTimeoutIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                stopActivePlaybackOnQueue(stopAudioEngine: true)
                resetDirectSynthesizerOnQueue()
            }
        }

        func enqueueResetDirectSynthesizerIfCurrent(token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                resetDirectSynthesizerOnQueue()
            }
        }

        func enqueueDeactivateAudioSession(expectedMode: AudioSessionMode?, matchingToken token: UInt64) {
            queue.async { [self] in
                guard isCurrent(token: token) else { return }
                stopAudioEngineOnQueue()
                deactivateAudioSessionOnQueue(expectedMode: expectedMode)
            }
        }

        private func stopActivePlaybackOnQueue(stopAudioEngine: Bool) {
            activeWriteToken = 0
            activePlaybackToken = 0
            pendingWriteSamples.removeAll(keepingCapacity: false)
            pendingWriteSampleRate = 0

            playerNode?.stop()
            if stopAudioEngine {
                stopAudioEngineOnQueue()
            }
            if let bufferSynthesizer, bufferSynthesizer.isSpeaking || bufferSynthesizer.isPaused {
                bufferSynthesizer.stopSpeaking(at: .immediate)
            }
            if let directSynthesizer, directSynthesizer.isSpeaking || directSynthesizer.isPaused {
                directSynthesizer.stopSpeaking(at: .immediate)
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
                if buffer.format.isInterleaved {
                    let interleaved = channelData[0]
                    if channelCount == 1 {
                        for i in 0..<frameCount {
                            mono[i] = interleaved[i]
                        }
                    } else {
                        for i in 0..<frameCount {
                            var sum: Float = 0
                            let base = i * channelCount
                            for ch in 0..<channelCount {
                                sum += interleaved[base + ch]
                            }
                            mono[i] = sum * invChannels
                        }
                    }
                } else {
                    if channelCount == 1 {
                        let src = channelData[0]
                        for i in 0..<frameCount {
                            mono[i] = src[i]
                        }
                    } else {
                        for i in 0..<frameCount {
                            var sum: Float = 0
                            for ch in 0..<channelCount {
                                sum += channelData[ch][i]
                            }
                            mono[i] = sum * invChannels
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

        private func buildTrimmedBuffer(samples: [Float], sampleRate: Double) -> AVAudioPCMBuffer? {
            let totalFrames = samples.count
            guard totalFrames > 0, sampleRate > 0 else { return nil }

            let threshold = silenceAmplitudeThreshold
            var firstAudible = 0
            while firstAudible < totalFrames && abs(samples[firstAudible]) < threshold {
                firstAudible += 1
            }
            guard firstAudible < totalFrames else { return nil }

            var lastAudible = totalFrames - 1
            while lastAudible > firstAudible && abs(samples[lastAudible]) < threshold {
                lastAudible -= 1
            }

            let leadPad = Int((sampleRate * leadingPadSeconds).rounded())
            let trailPad = Int((sampleRate * trailingPadSeconds).rounded())
            let startFrame = max(0, firstAudible - leadPad)
            let endFrame = min(totalFrames - 1, lastAudible + trailPad)
            let trimmedCount = endFrame - startFrame + 1
            guard trimmedCount > 0 else { return nil }

            guard let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
            ),
            let pcmBuffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(trimmedCount)
            ),
            let destination = pcmBuffer.floatChannelData?[0] else {
                return nil
            }

            pcmBuffer.frameLength = AVAudioFrameCount(trimmedCount)
            samples.withUnsafeBufferPointer { source in
                guard let base = source.baseAddress else { return }
                destination.update(from: base.advanced(by: startFrame), count: trimmedCount)
            }

            // Apply a short linear fade-out on the trimmed tail to prevent any click/pop.
            let fadeFrames = min(trimmedCount, Int((sampleRate * fadeOutSeconds).rounded()))
            if fadeFrames > 1 {
                let fadeStart = trimmedCount - fadeFrames
                for i in 0..<fadeFrames {
                    let gain = Float(fadeFrames - i) / Float(fadeFrames)
                    destination[fadeStart + i] *= gain
                }
            }

            return pcmBuffer
        }

        private func makeCacheKey(text: String, rate: Float, voice: AVSpeechSynthesisVoice?) -> String {
            let voiceID = voice?.identifier ?? "default"
            let rateBucket = Int((rate * 1000).rounded())
            return "\(voiceID)|\(rateBucket)|\(text)"
        }

        private func lookupCachedClipOnQueue(forKey key: String) -> AVAudioPCMBuffer? {
            guard var entry = clipCache[key] else { return nil }
            cacheAccessClock &+= 1
            entry.lastAccessTick = cacheAccessClock
            clipCache[key] = entry
            return entry.buffer
        }

        private func storeCachedClipOnQueue(_ buffer: AVAudioPCMBuffer, forKey key: String) {
            if let existing = clipCache.removeValue(forKey: key) {
                totalCachedFrames -= Int(existing.buffer.frameLength)
            }

            cacheAccessClock &+= 1
            clipCache[key] = CachedClip(buffer: buffer, lastAccessTick: cacheAccessClock)
            totalCachedFrames += Int(buffer.frameLength)

            while clipCache.count > maxCachedClips || totalCachedFrames > maxCachedFrames {
                guard let oldestKey = clipCache.min(by: { $0.value.lastAccessTick < $1.value.lastAccessTick })?.key,
                      let removed = clipCache.removeValue(forKey: oldestKey) else {
                    break
                }
                totalCachedFrames = max(0, totalCachedFrames - Int(removed.buffer.frameLength))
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

        private func getOrCreateBufferSynthesizerOnQueue() -> AVSpeechSynthesizer {
            if let bufferSynthesizer {
                return bufferSynthesizer
            }
            let created = AVSpeechSynthesizer()
            created.usesApplicationAudioSession = true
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

            let interruptionObserver = center.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: session,
                queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.queue.async { [self] in
                    let interruptedToken = self.activePlaybackToken
                    self.audioSessionMode = .inactive
                    self.stopActivePlaybackOnQueue(stopAudioEngine: true)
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
                    self.stopActivePlaybackOnQueue(stopAudioEngine: true)
                    self.resetAudioEngineOnQueue()
                    self.resetDirectSynthesizerOnQueue()
                    self.bufferSynthesizer = nil
                    self.clearClipCacheOnQueue()
                    self.consecutiveWriteFailures = 0
                    self.preferDirectSpeakFallback = false
                    if interruptedToken != 0, self.isCurrent(token: interruptedToken) {
                        Task { @MainActor [weak owner = self.owner] in
                            owner?.handleUtteranceEnded(token: interruptedToken, finishedNaturally: false)
                        }
                    }
                }
            }

            sessionObservers = [interruptionObserver, mediaResetObserver]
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
