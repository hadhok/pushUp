import AVFoundation
import CoreMotion
import PushUpCore
import QuartzCore

/// Ce que la caméra renvoie à l'interface pour chaque image traitée.
struct FrameUpdate {
    /// Horloge des images (secondes).
    var timestamp: TimeInterval
    /// Pompes comptées (validées en mode technique).
    var count: Int
    var repCompleted: Bool
    var pose: PoseFrame?
    var personVisible: Bool
    var signal: Double?
    var threshold: Double
    var depth: Double?
    var phaseLabel: String
    var personCount: Int
    var processingFPS: Double
    /// Rotation de secours utilisée par la détection.
    var turn: QuarterTurn
    /// Direction du haut dans l'image, d'après la gravité (nil si l'iPhone est à plat).
    var up: Vec2?
    var rotationAngle: Double
    /// Détails du mode technique.
    var form: PipelineOutput?
    /// Pompe comptée sur cette image (temps = horloge des images).
    var rep: RepSample?
    /// Calibrage du comptage simple (modes À distance et Au sol).
    var calibration: CalibrationState?
    /// Amplitude apprise, à mémoriser en fin de séance.
    var learnedAmplitude: Double?
}

/// Capture vidéo + détection Vision + comptage, selon le mode.
/// - La configuration de la session se fait sur `sessionQueue`.
/// - Le traitement des images se fait sur `videoQueue` ; `onUpdate` y est appelé.
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let previewLayer: AVCaptureVideoPreviewLayer
    let mode: DetectionMode

    var onUpdate: ((FrameUpdate) -> Void)?
    private(set) var position: AVCaptureDevice.Position = .front

    private let sessionQueue = DispatchQueue(label: "pushup.camera.session")
    private let videoQueue = DispatchQueue(label: "pushup.camera.video", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private var isConfigured = false

    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservations: [NSKeyValueObservation] = []

    // Gravité (CoreMotion) et rotation appliquée aux images : partagées entre files, protégées par un verrou.
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private let lock = NSLock()
    private var gravity: (x: Double, y: Double, z: Double)?
    private var appliedRotation: Double = 90
    private var mirrored = true

    // Accédés uniquement depuis videoQueue.
    private let detector = VisionPoseDetector()
    private let faceDetector = VisionFaceDetector()
    private var simplePipeline: SimplePushUpPipeline
    private var floorPipeline: FloorPushUpPipeline
    private var formPipeline: PushUpPipeline
    private var frameTimes: [CFTimeInterval] = []

    init(mode: DetectionMode = .body, strictness: Strictness = .standard, calibration: Double? = nil) {
        self.mode = mode
        simplePipeline = SimplePushUpPipeline(calibration: mode == .body ? calibration : nil)
        floorPipeline = FloorPushUpPipeline(calibration: mode == .floor ? calibration : nil)
        formPipeline = PushUpPipeline(strictness: strictness)
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        super.init()
    }

    // MARK: - Contrôle

    func start() {
        startMotion()
        sessionQueue.async {
            if !self.isConfigured { self.configure() }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func switchCamera() {
        sessionQueue.async {
            let newPosition: AVCaptureDevice.Position = self.position == .front ? .back : .front
            self.session.beginConfiguration()
            self.setInput(position: newPosition)
            self.session.commitConfiguration()
            self.configureOrientation()
        }
        resetCount()
    }

    func resetCount() {
        videoQueue.async {
            self.simplePipeline.reset()
            self.floorPipeline.reset()
            self.formPipeline.reset()
        }
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] data, _ in
            guard let self, let g = data?.gravity else { return }
            self.lock.lock()
            self.gravity = (g.x, g.y, g.z)
            self.lock.unlock()
        }
    }

    // MARK: - Configuration

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        setInput(position: position)

        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }
        session.commitConfiguration()
        configureOrientation()
        isConfigured = true
    }

    private func setInput(position: AVCaptureDevice.Position) {
        if let input {
            session.removeInput(input)
            self.input = nil
        }
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
            let newInput = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(newInput)
        else { return }
        session.addInput(newInput)
        input = newInput
        self.position = position
    }

    /// Rotation (portrait / paysage) et effet miroir, identiques pour l'aperçu et les images analysées.
    private func configureOrientation() {
        guard let device = input?.device else { return }

        if let connection = videoOutput.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = position == .front
            lock.lock()
            mirrored = connection.isVideoMirrored
            lock.unlock()
        }

        rotationObservations.removeAll()
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        applyCaptureRotation(coordinator.videoRotationAngleForHorizonLevelCapture)
        applyPreviewRotation(coordinator.videoRotationAngleForHorizonLevelPreview)

        rotationObservations.append(
            coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] coordinator, _ in
                let angle = coordinator.videoRotationAngleForHorizonLevelCapture
                self?.sessionQueue.async { self?.applyCaptureRotation(angle) }
            }
        )
        rotationObservations.append(
            coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] coordinator, _ in
                self?.applyPreviewRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
            }
        )
    }

    private func applyCaptureRotation(_ angle: CGFloat) {
        guard let connection = videoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        lock.lock()
        appliedRotation = Double(connection.videoRotationAngle)
        lock.unlock()
    }

    private func applyPreviewRotation(_ angle: CGFloat) {
        DispatchQueue.main.async {
            guard let connection = self.previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }

    // MARK: - Traitement des images

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds

        let now = CACurrentMediaTime()
        frameTimes.append(now)
        frameTimes.removeAll { now - $0 > 1 }
        let fps = Double(frameTimes.count)

        lock.lock()
        let g = gravity
        let rotation = appliedRotation
        let isMirrored = mirrored
        lock.unlock()
        let up = g.flatMap { GravityMapping.imageUp(gravityX: $0.x, gravityY: $0.y, gravityZ: $0.z, rotationAngle: rotation, mirrored: isMirrored) }

        switch mode {
        case .body:
            // Les images sont orientées par la connexion (videoRotationAngle) ; la gravité corrige le reste.
            let detection = try? detector.detect(pixelBuffer: pixelBuffer, orientation: .up, timestamp: timestamp)
            let out = simplePipeline.process(detection?.frame, up: up ?? Vec2(0, 1), at: timestamp)
            onUpdate?(FrameUpdate(
                timestamp: timestamp, count: out.count, repCompleted: out.repCompleted, pose: out.pose,
                personVisible: out.signal != nil, signal: out.signal, threshold: out.threshold, depth: out.depthProgress,
                phaseLabel: out.phase.rawValue, personCount: detection?.personCount ?? 0, processingFPS: fps,
                turn: detector.currentTurn, up: up, rotationAngle: rotation, form: nil,
                rep: out.rep, calibration: out.calibration, learnedAmplitude: out.learnedAmplitude
            ))

        case .floor:
            let faceSize = try? faceDetector.largestFaceSize(pixelBuffer: pixelBuffer)
            let out = floorPipeline.process(faceSize: faceSize ?? nil, at: timestamp)
            onUpdate?(FrameUpdate(
                timestamp: timestamp, count: out.count, repCompleted: out.repCompleted, pose: nil,
                personVisible: out.signal != nil, signal: out.signal, threshold: out.threshold, depth: out.depthProgress,
                phaseLabel: out.phase.rawValue, personCount: out.signal == nil ? 0 : 1, processingFPS: fps,
                turn: .none, up: up, rotationAngle: rotation, form: nil,
                rep: out.rep, calibration: out.calibration, learnedAmplitude: out.learnedAmplitude
            ))

        case .form:
            let detection = try? detector.detect(pixelBuffer: pixelBuffer, orientation: .up, timestamp: timestamp)
            let out = formPipeline.process(detection?.frame, up: up ?? Vec2(0, 1), at: timestamp)
            let validRep = out.events.compactMap { event -> RepResult? in
                if case .rep(let r) = event, r.isValid { return r } else { return nil }
            }.last
            onUpdate?(FrameUpdate(
                timestamp: timestamp, count: out.validCount, repCompleted: validRep != nil, pose: out.pose,
                personVisible: out.metrics != nil, signal: out.metrics?.elbowAngle, threshold: 0, depth: out.depthProgress,
                phaseLabel: out.phase.rawValue, personCount: detection?.personCount ?? 0, processingFPS: fps,
                turn: detector.currentTurn, up: up, rotationAngle: rotation, form: out,
                rep: validRep.map { RepSample(time: $0.endTime, duration: $0.duration, score: $0.formScore) },
                calibration: nil, learnedAmplitude: nil
            ))
        }
    }
}
