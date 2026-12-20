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
    private let warmUpTimeoutSeconds: Double = 1.8

    private var synthesizer: AVSpeechSynthesizer?
    private var preferredVoice: AVSpeechSynthesisVoice?
    private var hasResolvedVoice = false
    private var hasWarmedUp = false
    private var isWarmingUp = false
    private var activeUtteranceID: ObjectIdentifier?
    private var activeCompletion: ((Bool) -> Void)?
    private var safetyTimeoutTask: Task<Void, Never>?
    private var audioSessionMode: AudioSessionMode = .inactive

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

        configureAudioSession(mode: .warmUp)
        let activeSynthesizer = getOrCreateSynthesizer()

        let utterance = AVSpeechUtterance(string: "a")
        utterance.voice = preferredVoice
        utterance.volume = 0.0
        utterance.rate = AVSpeechUtteranceMaximumSpeechRate
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0

        let utteranceID = ObjectIdentifier(utterance)
        activeUtteranceID = utteranceID
        isWarmingUp = true
        scheduleSafetyTimeout(for: utteranceID, durationSeconds: warmUpTimeoutSeconds)
        activeSynthesizer.speak(utterance)

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled || self.activeUtteranceID != utteranceID {
                    if self.activeUtteranceID == utteranceID {
                        self.cancelUtterance(id: utteranceID)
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
                self?.cancelUtterance(id: utteranceID)
            }
        }

        isWarmingUp = false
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

        let utteranceID = startSpeaking(trimmed)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                if Task.isCancelled || self.activeUtteranceID != utteranceID {
                    if self.activeUtteranceID == utteranceID {
                        self.cancelUtterance(id: utteranceID)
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
                self?.cancelUtterance(id: utteranceID)
            }
        }
    }

    func stop() {
        if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        finishActiveUtterance(matching: nil, finishedNaturally: false, deactivateSession: true)
    }

    private func startSpeaking(_ trimmed: String) -> ObjectIdentifier {
        finishActiveUtterance(matching: nil, finishedNaturally: false, deactivateSession: false)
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

        let utteranceID = ObjectIdentifier(utterance)
        activeUtteranceID = utteranceID
        isWarmingUp = false
        isSpeaking = true
        let timeoutSeconds = max(3.5, min(7.0, Double(trimmed.count) * 0.18 + 2.5))
        scheduleSafetyTimeout(for: utteranceID, durationSeconds: timeoutSeconds)
        activeSynthesizer.speak(utterance)
        return utteranceID
    }

    private func cancelUtterance(id: ObjectIdentifier) {
        guard activeUtteranceID == id else { return }
        if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        finishActiveUtterance(matching: id, finishedNaturally: false, deactivateSession: true)
    }

    private func finishActiveUtterance(
        matching id: ObjectIdentifier?,
        finishedNaturally: Bool,
        deactivateSession: Bool
    ) {
        if let id, activeUtteranceID != id {
            return
        }

        safetyTimeoutTask?.cancel()
        safetyTimeoutTask = nil
        activeUtteranceID = nil
        isWarmingUp = false
        isSpeaking = false

        if deactivateSession {
            deactivateAudioSession()
        }

        let completion = activeCompletion
        activeCompletion = nil
        completion?(finishedNaturally)
    }

    private func scheduleSafetyTimeout(for utteranceID: ObjectIdentifier, durationSeconds: Double) {
        safetyTimeoutTask?.cancel()
        safetyTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(durationSeconds))
            guard !Task.isCancelled, let self, self.activeUtteranceID == utteranceID else { return }
            if let synthesizer = self.synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
                synthesizer.stopSpeaking(at: .immediate)
            }
            self.finishActiveUtterance(matching: utteranceID, finishedNaturally: true, deactivateSession: true)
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
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = mode == .warmUp ? [.mixWithOthers] : [.duckOthers]
        try? session.setCategory(.playback, mode: .spokenAudio, options: options)
        if (try? session.setActive(true)) != nil {
            audioSessionMode = mode
        }
    }

    private func deactivateAudioSession() {
        guard audioSessionMode != .inactive else { return }
        audioSessionMode = .inactive
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.finishActiveUtterance(matching: utteranceID, finishedNaturally: true, deactivateSession: true)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.finishActiveUtterance(matching: utteranceID, finishedNaturally: false, deactivateSession: true)
        }
    }
}
