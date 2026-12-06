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
    private var lastWasCount = false

    /// Au plus une correction toutes les 4 s, et pas plus de 2 fois de suite la même (§5.6).
    private let faultInterval: TimeInterval = 4
    private let maxSameFaultRepeats = 2

    /// Incrémenté à chaque phrase : la désactivation différée de la session audio est annulée si on reparle.
    private var speechGeneration = 0
    private var sessionActive = false

    override init() {
        super.init()
        synthesizer.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .mixWithOthers])
    }

    /// À appeler au début d'une séance : active l'audio et charge la voix (la toute première phrase
    /// peut sinon mettre plus d'une seconde à sortir, et les premiers comptes étaient perdus).
    func prepare() {
        guard voiceEnabled else { return }
        activateSession()
        let warmUp = AVSpeechUtterance(string: " ")
        warmUp.voice = voice
        warmUp.volume = 0
        synthesizer.speak(warmUp)
    }

    private func activateSession() {
        guard !sessionActive else { return }
        sessionActive = (try? AVAudioSession.sharedInstance().setActive(true)) != nil
    }

    func say(_ text: String, interrupt: Bool = false) {
        guard voiceEnabled else { return }
        speechGeneration += 1
        lastWasCount = false
        if interrupt, synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .word)
        }
        activateSession()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = 0.55
        synthesizer.speak(utterance)
    }

    func announceRep(_ count: Int) {
        playSound(valid: true)
        // Un compte remplace le précédent s'il n'est pas fini, mais n'interrompt pas une annonce.
        say("\(count)", interrupt: lastWasCount)
        lastWasCount = true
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

    /// Fin de séance : rend la main à la musique.
    func finish() {
        synthesizer.stopSpeaking(at: .word)
        deactivateSession()
    }

    private func deactivateSession() {
        guard sessionActive else { return }
        sessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.scheduleDeactivation() }
    }

    /// La musique reprend son volume 3 s après la dernière phrase (pas entre deux comptes rapprochés).
    private func scheduleDeactivation() {
        let generation = speechGeneration
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard generation == self.speechGeneration, !self.synthesizer.isSpeaking else { return }
            self.deactivateSession()
        }
    }
}
