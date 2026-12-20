import AVFoundation
import Foundation
import Observation

@Observable
@MainActor
final class WordSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false

    private let speechRateMultiplier: Float = 0.9

    private var synthesizer: AVSpeechSynthesizer?
    private var preferredVoice: AVSpeechSynthesisVoice?
    private var hasResolvedVoice = false
    private var activeUtteranceID: ObjectIdentifier?
    private var activeCompletion: ((Bool) -> Void)?
    private var safetyTimeoutTask: Task<Void, Never>?
    private var isAudioSessionActive = false

    override init() {
        super.init()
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
        if let synthesizer, synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        finishActiveUtterance(matching: nil, finishedNaturally: false, deactivateSession: true)
    }

    private func startSpeaking(_ trimmed: String) -> ObjectIdentifier {
        finishActiveUtterance(matching: nil, finishedNaturally: false, deactivateSession: false)
        configureAudioSession()

        let activeSynthesizer = getOrCreateSynthesizer()
        if activeSynthesizer.isSpeaking {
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
        isSpeaking = true
        scheduleSafetyTimeout(for: utteranceID, characterCount: trimmed.count)
        activeSynthesizer.speak(utterance)
        return utteranceID
    }

    private func cancelUtterance(id: ObjectIdentifier) {
        guard activeUtteranceID == id else { return }
        if let synthesizer, synthesizer.isSpeaking {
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
        isSpeaking = false

        if deactivateSession {
            deactivateAudioSession()
        }

        let completion = activeCompletion
        activeCompletion = nil
        completion?(finishedNaturally)
    }

    private func scheduleSafetyTimeout(for utteranceID: ObjectIdentifier, characterCount: Int) {
        safetyTimeoutTask?.cancel()
        let timeoutSeconds = max(3.5, min(7.0, Double(characterCount) * 0.18 + 2.5))
        safetyTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard !Task.isCancelled, let self, self.activeUtteranceID == utteranceID else { return }
            if let synthesizer = self.synthesizer, synthesizer.isSpeaking {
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
            preferredVoice = AVSpeechSynthesisVoice(language: "en-US")
                ?? AVSpeechSynthesisVoice(language: "en-GB")
                ?? AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix("en") }
        }
        return preferredVoice
    }

    private func configureAudioSession() {
        guard !isAudioSessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        if (try? session.setActive(true)) != nil {
            isAudioSessionActive = true
        }
    }

    private func deactivateAudioSession() {
        guard isAudioSessionActive else { return }
        isAudioSessionActive = false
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
