import AudioToolbox
import AVFoundation
import PushUpCore

/// Coach vocal (§8) : compte, corrections de forme, annonces. Baisse le volume de la musique pendant qu'il parle.
@MainActor
final class SpeechCoach: NSObject, AVSpeechSynthesizerDelegate {
    var voiceEnabled = true
    var soundsEnabled = true

    private let synthesizer = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "fr-FR")
    private var lastFaultTime: Date = .distantPast
    private var lastFault: FormFault?
    private var sameFaultStreak = 0

    /// Au plus une correction toutes les 4 s, et pas plus de 2 fois de suite la même (§5.6).
    private let faultInterval: TimeInterval = 4
    private let maxSameFaultRepeats = 2

    override init() {
        super.init()
        synthesizer.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .mixWithOthers])
    }

    func say(_ text: String, interrupt: Bool = false) {
        guard voiceEnabled else { return }
        if interrupt, synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = 0.55
        synthesizer.speak(utterance)
    }

    func announceRep(_ count: Int) {
        playSound(valid: true)
        say("\(count)", interrupt: true)
    }

    func announceRejected(_ fault: FormFault?) {
        playSound(valid: false)
        if let fault { correct(fault, force: true) }
    }

    /// Correction de forme, avec limitation de fréquence. `force` ignore l'intervalle (rejet d'une pompe).
    func correct(_ fault: FormFault, force: Bool = false) {
        let now = Date()
        if fault == lastFault {
            if sameFaultStreak >= maxSameFaultRepeats, now.timeIntervalSince(lastFaultTime) < 20 { return }
        } else {
            sameFaultStreak = 0
        }
        if !force, now.timeIntervalSince(lastFaultTime) < faultInterval { return }
        lastFault = fault
        lastFaultTime = now
        sameFaultStreak += 1
        say(fault.feedback)
    }

    func resetFeedbackHistory() {
        lastFault = nil
        sameFaultStreak = 0
        lastFaultTime = .distantPast
    }

    private func playSound(valid: Bool) {
        guard soundsEnabled else { return }
        // Sons système : 1057 (« tink ») pour une pompe validée, 1073 pour une pompe rejetée.
        AudioServicesPlaySystemSound(valid ? 1057 : 1073)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.synthesizer.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
