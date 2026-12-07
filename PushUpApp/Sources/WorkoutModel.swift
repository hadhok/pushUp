import AVFoundation
import Observation
import PushUpCore

/// État de l'écran de séance, alimenté par `CameraController`.
/// Séance libre (compteur total) ou guidée par le programme (séries, repos).
@MainActor
@Observable
final class WorkoutModel {
    enum CameraAccess { case unknown, granted, denied }

    var access: CameraAccess = .unknown

    let mode: DetectionMode
    /// Séance guidée (programme), sinon nil.
    private(set) var guided: GuidedSessionTracker?

    var count = 0
    var personVisible = false
    var phaseLabel = ""
    var depth: Double?
    var pose: PoseFrame?
    var personCount = 0
    var fps: Double = 0
    var signal: Double?
    var threshold: Double = 0
    var turn: QuarterTurn = .none
    var up: Vec2?
    var rotationAngle: Double = 0
    /// Horloge des images (pour le compte à rebours du repos).
    var frameTime: TimeInterval = 0

    // Mode technique
    var rejectedCount = 0
    var feedback: String?
    var lastRep: RepResult?
    var averageFormScore: Int?
    var formStatus: SessionStatus = .noPerson
    var metrics: ProfileMetrics?
    /// Conditions de départ du mode Technique (affichées tant que la série n'a pas démarré).
    var formChecklist: [FormCheck] = []
    var formUpAngle: Double = 0
    var formWaiting = true
    @ObservationIgnored private var scores: [Int] = []

    /// Calibrage du comptage (modes À distance et Au sol).
    var calibration: CalibrationState?
    @ObservationIgnored private var learnedAmplitude: Double?
    /// Détail de chaque pompe (temps depuis la première image).
    private(set) var repLog: [RepSample] = []
    @ObservationIgnored private var firstFrameTime: TimeInterval?

    var showSkeleton = false
    var showDebug = false
    var voiceEnabled: Bool {
        didSet { coach.voiceEnabled = voiceEnabled }
    }
    /// Début de la séance.
    let startDate = Date()

    @ObservationIgnored let camera: CameraController
    @ObservationIgnored private let coach = SpeechCoach()
    @ObservationIgnored private var announcedFirstSet = false
    @ObservationIgnored private var lastRestAnnouncement: Int?
    @ObservationIgnored private let liveActivity = LiveActivityController()
    @ObservationIgnored private var stopped = false
    /// Fin du repos en cours, fixée au début du repos (pour la Live Activity).
    @ObservationIgnored private var restEndDate: Date?

    init(mode: DetectionMode = .body, plan: PlannedSession? = nil) {
        self.mode = mode
        guided = plan.map { GuidedSessionTracker(plan: $0) }
        let strictness = Strictness(rawValue: UserDefaults.standard.string(forKey: SettingsKey.strictness) ?? "") ?? .standard
        camera = CameraController(mode: mode, strictness: strictness, calibration: CalibrationStore.load(mode))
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

    func start() {
        stopped = false
        coach.prepare()
        camera.start()
        liveActivity.start(title: activityTitle, modeLabel: mode.label, startedAt: startDate, state: activityState)
    }

    /// Fin de séance : arrête la caméra, mémorise le calibrage, termine la Live Activity.
    func stop() {
        guard !stopped else { return }
        stopped = true
        camera.stop()
        coach.finish()
        if let learnedAmplitude { CalibrationStore.save(learnedAmplitude, for: mode) }
        liveActivity.end(activityState)
    }

    private var activityTitle: String {
        guard let plan = guided?.plan else { return "Séance libre" }
        if plan.isMini { return "Mini-série" }
        return plan.isTest ? "Test du maximum" : "Niveau \(plan.level) · Jour \(plan.day)"
    }

    private var activityState: WorkoutActivityAttributes.ContentState {
        guard let g = guided else {
            return .init(count: count, total: count)
        }
        let set = g.currentSet
        return .init(
            count: g.currentCount, total: g.resultReps.reduce(0, +),
            setNumber: g.isFinished ? nil : min(g.setIndex + 1, g.plan.sets.count), setCount: g.plan.sets.count,
            setTarget: g.plan.isTest ? nil : set?.target, setIsMax: set?.isMax ?? false,
            restEnd: restEndDate, finished: g.isFinished
        )
    }

    func reset() {
        camera.resetCount()
        count = 0
        rejectedCount = 0
        feedback = nil
        lastRep = nil
        averageFormScore = nil
        scores = []
        repLog = []
        if let plan = guided?.plan { guided = GuidedSessionTracker(plan: plan) }
    }

    func switchCamera() {
        camera.switchCamera()
        reset()
    }

    func endSet() {
        guard var g = guided else { return }
        let events = g.endSet(now: frameTime)
        guided = g
        speak(events)
    }

    func skipRest() {
        guard var g = guided else { return }
        let events = g.skipRest()
        guided = g
        speak(events)
    }

    /// Pompes par série pour la séance guidée (série en cours incluse).
    var setReps: [Int] { guided?.resultReps ?? [] }
    var isGuidedFinished: Bool { guided?.isFinished ?? false }
    var restRemaining: Int? { guided?.restRemaining(now: frameTime).map { Int($0.rounded(.up)) } }

    var statusMessage: String {
        if mode == .form { return formStatus.message }
        if personVisible { return "Faites vos pompes" }
        switch mode {
        case .floor: return "Placez votre visage au-dessus de l'iPhone"
        default: return "Placez-vous dans le champ de la caméra"
        }
    }

    // MARK: - Mise à jour

    private func apply(_ update: FrameUpdate) {
        pose = update.pose
        personVisible = update.personVisible
        depth = update.depth
        phaseLabel = update.phaseLabel
        count = update.count
        personCount = update.personCount
        fps = update.processingFPS
        signal = update.signal
        threshold = update.threshold
        turn = update.turn
        up = update.up
        rotationAngle = update.rotationAngle
        frameTime = update.timestamp
        if firstFrameTime == nil { firstFrameTime = update.timestamp }
        calibration = update.calibration
        if let learned = update.learnedAmplitude { learnedAmplitude = learned }
        if var rep = update.rep {
            rep.time -= firstFrameTime ?? rep.time
            rep.set = guided?.setIndex ?? 0
            repLog.append(rep)
        }

        if let form = update.form { applyForm(form, personCount: update.personCount) }
        defer {
            if let remaining = guided?.restRemaining(now: frameTime) {
                if restEndDate == nil { restEndDate = Date().addingTimeInterval(remaining) }
            } else {
                restEndDate = nil
            }
            liveActivity.update(activityState)
        }

        if var g = guided {
            if !announcedFirstSet && personVisible {
                announcedFirstSet = true
                announceSet(index: 0, plan: g.plan)
            }
            let events = g.update(total: update.count, now: update.timestamp)
            guided = g
            if update.repCompleted, g.phase == .counting {
                coach.announceRep(g.currentCount)
            }
            speak(events)
            announceRestCountdown()
        } else if update.repCompleted {
            coach.announceRep(update.count)
        }
    }

    private func applyForm(_ out: PipelineOutput, personCount: Int) {
        metrics = out.metrics
        rejectedCount = out.rejectedCount
        formWaiting = out.phase == .waiting
        formUpAngle = out.upAngle
        formChecklist = formWaiting ? FormCheck.checklist(out) : []
        let status = SessionStatus.from(out, personCount: personCount)
        if status != formStatus {
            formStatus = status
            if case .paused(.lostTracking) = status { coach.say(status.message) }
        }
        for event in out.events {
            switch event {
            case .ready:
                feedback = nil
                if guided == nil { coach.say("C'est parti", interrupt: true) }
            case .rep(let rep):
                lastRep = rep
                if rep.isValid {
                    scores.append(rep.formScore)
                    averageFormScore = scores.reduce(0, +) / scores.count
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
                break
            }
        }
    }

    // MARK: - Voix (séance guidée)

    private func announceSet(index: Int, plan: PlannedSession) {
        guard index < plan.sets.count else { return }
        let set = plan.sets[index]
        if plan.isTest {
            coach.say("Test : faites le maximum de pompes. C'est parti !", interrupt: true)
        } else if set.isMax {
            coach.say("Dernière série : au moins \(set.target), puis le maximum.", interrupt: true)
        } else {
            coach.say("Série \(index + 1) sur \(plan.sets.count) : \(set.target) pompes.", interrupt: true)
        }
    }

    private func speak(_ events: [GuidedSessionTracker.Event]) {
        guard let plan = guided?.plan else { return }
        for event in events {
            switch event {
            case .setCompleted(_, let reps, let isLast):
                if !isLast {
                    coach.say("Série terminée : \(reps). Repos \(plan.restSeconds) secondes.", interrupt: true)
                    lastRestAnnouncement = nil
                }
            case .restOver(let next):
                announceSet(index: next, plan: plan)
            case .finished:
                coach.say("Séance terminée. Bravo !", interrupt: true)
            }
        }
    }

    private func announceRestCountdown() {
        guard let remaining = restRemaining else { return }
        if remaining == 10 && lastRestAnnouncement != 10 {
            lastRestAnnouncement = 10
            coach.say("10 secondes")
        } else if remaining == 3 && lastRestAnnouncement != 3 {
            lastRestAnnouncement = 3
            coach.say("3, 2, 1")
        }
    }
}
