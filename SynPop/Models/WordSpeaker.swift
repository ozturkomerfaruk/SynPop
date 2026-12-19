import AVFoundation
import Foundation
import Observation

@Observable
@MainActor
final class WordSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false

    private var synthesizer: AVSpeechSynthesizer?
    private var preferredVoice: AVSpeechSynthesisVoice?
    private var hasResolvedVoice = false
    private var activeUtteranceID: ObjectIdentifier?
    private var isAudioSessionActive = false

    override init() {
        super.init()
    }

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        configureAudioSession()

        let activeSynthesizer = getOrCreateSynthesizer()
        if activeSynthesizer.isSpeaking {
            activeSynthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = resolveVoice()
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0

        activeUtteranceID = ObjectIdentifier(utterance)
        isSpeaking = true
        activeSynthesizer.speak(utterance)
    }

    func stop() {
        activeUtteranceID = nil
        if let synthesizer, synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        deactivateAudioSession()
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
        Task { @MainActor in
            if self.activeUtteranceID == utteranceID {
                self.activeUtteranceID = nil
                self.isSpeaking = false
                self.deactivateAudioSession()
            }
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor in
            if self.activeUtteranceID == utteranceID {
                self.activeUtteranceID = nil
                self.isSpeaking = false
                self.deactivateAudioSession()
            }
        }
    }
}
