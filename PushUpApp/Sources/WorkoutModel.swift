import AVFoundation
import Observation
import PushUpCore

/// État de l'écran de séance, alimenté par `CameraController`.
@MainActor
@Observable
final class WorkoutModel {
    enum CameraAccess { case unknown, granted, denied }

    var access: CameraAccess = .unknown

    var validCount = 0
    var rejectedCount = 0
    var phase: RepPhase = .waiting
    var status: SessionStatus = .noPerson
    /// Dernier message de correction affiché.
    var feedback: String?
    /// Résultat de la dernière pompe (pour un flash vert / rouge).
    var lastRep: RepResult?
    var depth: Double?
    var pose: PoseFrame?
    var metrics: ProfileMetrics?
    var personCount = 0
    var fps: Double = 0
    var averageFormScore: Int?

    var showSkeleton = true
    var showDebug = false
    var voiceEnabled = true {
        didSet { coach.voiceEnabled = voiceEnabled }
    }
    var strictness: Strictness = .standard {
        didSet { camera.setStrictness(strictness) }
    }

    @ObservationIgnored let camera = CameraController()
    @ObservationIgnored private let coach = SpeechCoach()

    init() {
        camera.onUpdate = { [weak self] update in
            Task { @MainActor in self?.apply(update) }
        }
    }

    // MARK: - Permission caméra

    func refreshAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: access = .granted
        case .notDetermined: access = .unknown
        default: access = .denied
        }
    }

    func requestAccess() async {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        access = granted ? .granted : .denied
    }

    // MARK: - Contrôle

    func start() { camera.start() }
    func stop() { camera.stop() }

    func reset() {
        camera.resetCount()
        coach.resetFeedbackHistory()
        validCount = 0
        rejectedCount = 0
        feedback = nil
        lastRep = nil
        averageFormScore = nil
        scores = []
    }

    func switchCamera() {
        camera.switchCamera()
        reset()
    }

    // MARK: - Mise à jour

    @ObservationIgnored private var scores: [Int] = []

    private func apply(_ update: FrameUpdate) {
        let out = update.output
        pose = out.pose
        metrics = out.metrics
        depth = out.depthProgress
        phase = out.phase
        validCount = out.validCount
        rejectedCount = out.rejectedCount
        personCount = update.personCount
        fps = update.processingFPS

        let newStatus = SessionStatus.from(out, personCount: update.personCount)
        if newStatus != status {
            status = newStatus
            announce(newStatus)
        }

        for event in out.events {
            switch event {
            case .ready:
                feedback = nil
                coach.say("C'est parti", interrupt: true)
            case .rep(let rep):
                lastRep = rep
                if rep.isValid {
                    scores.append(rep.formScore)
                    averageFormScore = scores.reduce(0, +) / scores.count
                    coach.announceRep(out.validCount)
                    if let warning = rep.warnings.first {
                        feedback = warning.feedback
                        coach.correct(warning)
                    } else {
                        feedback = nil
                    }
                } else {
                    let fault = rep.rejectionFaults.first
                    feedback = fault.map { "Non comptée : \($0.feedback.lowercased())" }
                    coach.announceRejected(fault)
                }
            case .paused:
                break // annoncé via le changement de statut
            }
        }
    }

    private func announce(_ status: SessionStatus) {
        switch status {
        case .paused(.lostTracking), .multiplePeople:
            coach.say(status.message)
        case .paused:
            if validCount > 0 { coach.say("Série en pause. \(validCount) pompes.") }
        default:
            break
        }
    }
}
