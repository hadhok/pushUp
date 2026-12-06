import AVFoundation
import PushUpCore
import QuartzCore

/// Ce que la caméra renvoie à l'interface pour chaque image traitée.
struct FrameUpdate {
    var output: SimplePipelineOutput
    var personCount: Int
    var processingFPS: Double
    /// Rotation de secours utilisée par la détection (corps à l'horizontale).
    var turn: QuarterTurn
}

/// Capture vidéo + détection Vision + pipeline de comptage.
/// - La configuration de la session se fait sur `sessionQueue`.
/// - Le traitement des images (Vision + pipeline) se fait sur `videoQueue`.
/// - `onUpdate` est appelé sur `videoQueue`.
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

    // Accédés uniquement depuis videoQueue.
    private let detector = VisionPoseDetector()
    private var pipeline = SimplePushUpPipeline()
    private let faceDetector = VisionFaceDetector()
    private var floorPipeline = FloorPushUpPipeline()
    private var frameTimes: [CFTimeInterval] = []

    init(mode: DetectionMode = .body) {
        self.mode = mode
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        super.init()
    }

    // MARK: - Contrôle

    func start() {
        sessionQueue.async {
            if !self.isConfigured { self.configure() }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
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
            self.pipeline.reset()
            self.floorPipeline.reset()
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

    /// Rotation (portrait / paysage) et effet miroir, identiques pour l'aperçu et les images analysées,
    /// afin que le squelette se superpose exactement à l'aperçu.
    private func configureOrientation() {
        guard let device = input?.device else { return }

        if let connection = videoOutput.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = position == .front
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
        guard let connection = videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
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

        switch mode {
        case .body:
            // Les images sont déjà orientées par la connexion (videoRotationAngle) : orientation .up.
            let detection = try? detector.detect(pixelBuffer: pixelBuffer, orientation: .up, timestamp: timestamp)
            let result = pipeline.process(detection?.frame, at: timestamp)
            onUpdate?(FrameUpdate(
                output: result,
                personCount: detection?.personCount ?? 0,
                processingFPS: Double(frameTimes.count),
                turn: detector.currentTurn
            ))
        case .floor:
            let faceSize = try? faceDetector.largestFaceSize(pixelBuffer: pixelBuffer)
            let result = floorPipeline.process(faceSize: faceSize, at: timestamp)
            onUpdate?(FrameUpdate(
                output: result,
                personCount: faceSize == nil ? 0 : 1,
                processingFPS: Double(frameTimes.count),
                turn: .none
            ))
        }
    }
}
