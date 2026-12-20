import AVFoundation
import Foundation
import Observation

@Observable
@MainActor
final class WordSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private enum AudioSessionMode: Equatable {
        case inactive
        case warmUp
        case playback
    }

    private(set) var isSpeaking = false

    private let speechRateMultiplier: Float = 0.9
    private let warmUpTimeoutSeconds: Double = 3.0
    private let idleAudioSessionDeactivationSeconds: Double = 1.5

    private var synthesizer: AVSpeechSynthesizer?
    private var preferredVoice: AVSpeechSynthesisVoice?
    private var hasResolvedVoice = false
    private var hasWarmedUp = false
    private var isWarmingUp = false
    private var activeUtterance: AVSpeechUtterance?
    private var activeUtteranceUTF16Length = 0
    private var activeUtteranceToken: UInt64 = 0
    private var activeCompletion: ((Bool) -> Void)?
    private var safetyTimeoutTask: Task<Void, Never>?
    private var idleDeactivationTask: Task<Void, Never>?
    private var audioSessionMode: AudioSessionMode = .inactive
    nonisolated private let audioSessionQueue = DispatchQueue(
        label: "SynPop.WordSpeaker.AudioSession",
        qos: .userInitiated
    )

    override init() {
        super.init()
    }

    /// Primes the voice catalog, AVAudioSession, and AVSpeechSynthesizer render pipeline silently
    /// during app launch so the very first spoken word plays without cold-start delay.
    func warmUp() async {
        guard !hasWarmedUp, !isWarmingUp, !isSpeaking else { return }
        hasWarmedUp = true

        if !hasResolvedVoice {
            let identifier = await Task.detached(priority: .userInitiated) {
                Self.lookupPreferredVoiceIdentifier()
            }.value
            preferredVoice = identifier.flatMap(AVSpeechSynthesisVoice.init(identifier:))
                ?? Self.resolveVoiceSynchronously()
            hasResolvedVoice = true
        }

        guard !Task.isCancelled, !isSpeaking else { return }

        idleDeactivationTask?.cancel()
        idleDeactivationTask = nil
        configureAudioSession(mode: .warmUp)
        let activeSynthesizer = getOrCreateSynthesizer()

        let utterance = AVSpeechUtterance(string: "a")
        utterance.voice = preferredVoice
        utterance.volume = 0.0
        utterance.rate = AVSpeechUtteranceMaximumSpeechRate
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0

        activeUtteranceToken &+= 1
        let token = activeUtteranceToken
        activeUtterance = utterance
        activeUtteranceUTF16Length = 1
        isWarmingUp = true
        scheduleSafetyTimeout(for: token, durationSeconds: warmUpTimeoutSeconds)
        activeSynthesizer.speak(utterance)

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled || self.activeUtteranceToken != token || self.activeUtterance == nil {
                    if self.activeUtteranceToken == token {
                        self.cancelUtterance(token: token)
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
                self?.cancelUtterance(token: token)
            }
        }

        isWarmingUp = false
        deactivateAudioSessionAsync(expectedMode: .warmUp)
    }

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = startSpeaking(trimmed)
    }

    @discardableResult
    func speakAndWait(_ text: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Task.isCancelled else { return false }

        let token = startSpeaking(trimmed)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                if Task.isCancelled || self.activeUtteranceToken != token || self.activeUtterance == nil {
                    if self.activeUtteranceToken == token {
                        self.cancelUtterance(token: token)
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
                self?.cancelUtterance(token: token)
            }
        }
    }

    func stop() {
        idleDeactivationTask?.cancel()
        idleDeactivationTask = nil
        if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        finishActiveUtterance(matching: nil, finishedNaturally: false, sessionAction: .deactivateNow)
    }

    private enum SessionEndAction {
        case keepActive
        case scheduleIdleDeactivation
        case deactivateNow
    }

    private func startSpeaking(_ trimmed: String) -> UInt64 {
        idleDeactivationTask?.cancel()
        idleDeactivationTask = nil
        finishActiveUtterance(matching: nil, finishedNaturally: false, sessionAction: .keepActive)
        configureAudioSession(mode: .playback)

        let activeSynthesizer = getOrCreateSynthesizer()
        if activeSynthesizer.isSpeaking || activeSynthesizer.isPaused {
            activeSynthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = resolveVoice()
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * speechRateMultiplier
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0

        activeUtteranceToken &+= 1
        let token = activeUtteranceToken
        activeUtterance = utterance
        activeUtteranceUTF16Length = trimmed.utf16.count
        isWarmingUp = false
        isSpeaking = true
        let timeoutSeconds = max(2.2, min(4.8, Double(trimmed.count) * 0.14 + 1.6))
        scheduleSafetyTimeout(for: token, durationSeconds: timeoutSeconds)
        activeSynthesizer.speak(utterance)
        return token
    }

    private func cancelUtterance(token: UInt64) {
        guard activeUtteranceToken == token, activeUtterance != nil else { return }
        if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        finishActiveUtterance(matching: token, finishedNaturally: false, sessionAction: .scheduleIdleDeactivation)
    }

    private func finishActiveUtterance(
        matching token: UInt64?,
        finishedNaturally: Bool,
        sessionAction: SessionEndAction
    ) {
        if let token, activeUtteranceToken != token || activeUtterance == nil {
            return
        }

        safetyTimeoutTask?.cancel()
        safetyTimeoutTask = nil
        activeUtterance = nil
        activeUtteranceUTF16Length = 0
        isWarmingUp = false
        isSpeaking = false

        // Always resume waiting UI callers FIRST so interaction never waits on CoreAudio teardown.
        let completion = activeCompletion
        activeCompletion = nil
        completion?(finishedNaturally)

        switch sessionAction {
        case .keepActive:
            break
        case .scheduleIdleDeactivation:
            scheduleIdleAudioSessionDeactivation()
        case .deactivateNow:
            deactivateAudioSessionAsync(expectedMode: nil)
        }
    }

    private func scheduleSafetyTimeout(for token: UInt64, durationSeconds: Double) {
        safetyTimeoutTask?.cancel()
        safetyTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(durationSeconds))
            guard !Task.isCancelled,
                  let self,
                  self.activeUtteranceToken == token,
                  self.activeUtterance != nil else {
                return
            }
            if let synthesizer = self.synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
                synthesizer.stopSpeaking(at: .immediate)
            }
            let action: SessionEndAction = self.isWarmingUp ? .deactivateNow : .scheduleIdleDeactivation
            self.finishActiveUtterance(matching: token, finishedNaturally: true, sessionAction: action)
        }
    }

    private func scheduleIdleAudioSessionDeactivation() {
        idleDeactivationTask?.cancel()
        let delay = idleAudioSessionDeactivationSeconds
        idleDeactivationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled,
                  let self,
                  !self.isSpeaking,
                  !self.isWarmingUp else {
                return
            }
            self.deactivateAudioSessionAsync(expectedMode: .playback)
        }
    }

    private func getOrCreateSynthesizer() -> AVSpeechSynthesizer {
        if let synthesizer {
            return synthesizer
        }
        let created = AVSpeechSynthesizer()
        created.delegate = self
        synthesizer = created
        return created
    }

    private func resolveVoice() -> AVSpeechSynthesisVoice? {
        if !hasResolvedVoice {
            hasResolvedVoice = true
            preferredVoice = Self.resolveVoiceSynchronously()
        }
        return preferredVoice
    }

    private static func resolveVoiceSynchronously() -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice(language: "en-US")
            ?? AVSpeechSynthesisVoice(language: "en-GB")
            ?? AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix("en") }
    }

    nonisolated private static func lookupPreferredVoiceIdentifier() -> String? {
        let voice = AVSpeechSynthesisVoice(language: "en-US")
            ?? AVSpeechSynthesisVoice(language: "en-GB")
            ?? AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix("en") }
        return voice?.identifier
    }

    private func configureAudioSession(mode: AudioSessionMode) {
        guard audioSessionMode != mode else { return }
        let options: AVAudioSession.CategoryOptions = mode == .warmUp ? [.mixWithOthers] : [.duckOthers]
        let activated = audioSessionQueue.sync {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio, options: options)
            return (try? session.setActive(true)) != nil
        }
        if activated {
            audioSessionMode = mode
        }
    }

    private func deactivateAudioSessionAsync(expectedMode: AudioSessionMode?) {
        guard audioSessionMode != .inactive else { return }
        if let expectedMode, audioSessionMode != expectedMode {
            return
        }
        audioSessionMode = .inactive
        let queue = audioSessionQueue
        queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        let rangeEnd = characterRange.location + characterRange.length
        let wordLength = characterRange.length
        Task { @MainActor [weak self] in
            guard let self,
                  !self.isWarmingUp,
                  let active = self.activeUtterance,
                  ObjectIdentifier(active) == utteranceID,
                  rangeEnd >= self.activeUtteranceUTF16Length else {
                return
            }
            // Final word has begun speaking; tighten fallback in case iOS drops `didFinish`.
            let fallbackSeconds = max(0.80, min(2.2, Double(wordLength) * 0.095 + 0.52))
            self.scheduleSafetyTimeout(for: self.activeUtteranceToken, durationSeconds: fallbackSeconds)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self,
                  let active = self.activeUtterance,
                  ObjectIdentifier(active) == utteranceID else {
                return
            }
            let action: SessionEndAction = self.isWarmingUp ? .deactivateNow : .scheduleIdleDeactivation
            self.finishActiveUtterance(
                matching: self.activeUtteranceToken,
                finishedNaturally: true,
                sessionAction: action
            )
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self,
                  let active = self.activeUtterance,
                  ObjectIdentifier(active) == utteranceID else {
                return
            }
            let action: SessionEndAction = self.isWarmingUp ? .deactivateNow : .scheduleIdleDeactivation
            self.finishActiveUtterance(
                matching: self.activeUtteranceToken,
                finishedNaturally: false,
                sessionAction: action
            )
        }
    }
}
