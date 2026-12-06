import AVFoundation
import Observation
import PushUpCore

/// État de l'écran de séance, alimenté par `CameraController`. Comptage simple, sans contrôle de la technique.
@MainActor
@Observable
final class WorkoutModel {
    enum CameraAccess { case unknown, granted, denied }

    var access: CameraAccess = .unknown

    var count = 0
    var personVisible = false
    var phase: MotionRepCounter.Phase = .idle
    var depth: Double?
    var pose: PoseFrame?
    var personCount = 0
    var fps: Double = 0
    var signal: Double?
    var threshold: Double = 0
    var turn: QuarterTurn = .none

    var showSkeleton = true
    var showDebug = false
    var voiceEnabled: Bool {
        didSet { coach.voiceEnabled = voiceEnabled }
    }
    /// Début de la séance.
    let startDate = Date()

    let mode: DetectionMode
    @ObservationIgnored let camera: CameraController
    @ObservationIgnored private let coach = SpeechCoach()

    init(mode: DetectionMode = .body) {
        self.mode = mode
        camera = CameraController(mode: mode)
        voiceEnabled = UserDefaults.standard.object(forKey: SettingsKey.voiceEnabled) as? Bool ?? true
        coach.voiceEnabled = voiceEnabled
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
        count = 0
    }

    func switchCamera() {
        camera.switchCamera()
        count = 0
    }

    // MARK: - Mise à jour

    var statusMessage: String {
        if personVisible { return "Faites vos pompes" }
        switch mode {
        case .body: return "Placez-vous dans le champ de la caméra"
        case .floor: return "Placez votre visage au-dessus de l'iPhone"
        }
    }

    private func apply(_ update: FrameUpdate) {
        let out = update.output
        pose = out.pose
        personVisible = out.signal != nil
        depth = out.depthProgress
        phase = out.phase
        count = out.count
        personCount = update.personCount
        fps = update.processingFPS
        signal = out.signal
        threshold = out.threshold
        turn = update.turn

        if out.repCompleted {
            coach.announceRep(out.count)
        }
    }
}
