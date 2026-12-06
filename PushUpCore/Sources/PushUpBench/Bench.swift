// Banc de test de la détection (§10.1 des specs).
// Lit des vidéos annotées, les passe dans Vision + PushUpPipeline, compare au nombre attendu.
//
// Usage :
//   swift run -c release pushup-bench <manifest.json> [--csv <dossier>] [--fps 30] [--min-accuracy 0.95]

#if os(macOS) && canImport(Vision)
import AVFoundation
import Foundation
import PushUpCore
import Vision

struct Manifest: Decodable {
    struct Video: Decodable {
        var file: String
        var expectedValid: Int
        var expectedRejected: Int?
        var strictness: Strictness?
        var notes: String?
    }
    var videos: [Video]
}

struct VideoResult {
    var name: String
    var expectedValid: Int
    var countedValid: Int
    var expectedRejected: Int?
    var countedRejected: Int
    var frames: Int
    var processingFPS: Double
    var error: String?

    var absoluteError: Int { abs(countedValid - expectedValid) }
}

struct Options {
    var manifestPath: String
    var csvDirectory: URL?
    var targetFPS: Double = 30
    var minAccuracy: Double = 0.95

    init(arguments: [String]) throws {
        var args = arguments.dropFirst()
        var manifest: String?
        while let arg = args.popFirst() {
            switch arg {
            case "--csv":
                guard let v = args.popFirst() else { throw BenchError.usage }
                csvDirectory = URL(fileURLWithPath: v, isDirectory: true)
            case "--fps":
                guard let v = args.popFirst(), let d = Double(v) else { throw BenchError.usage }
                targetFPS = d
            case "--min-accuracy":
                guard let v = args.popFirst(), let d = Double(v) else { throw BenchError.usage }
                minAccuracy = d
            case "-h", "--help":
                throw BenchError.usage
            default:
                manifest = arg
            }
        }
        guard let manifest else { throw BenchError.usage }
        manifestPath = manifest
    }
}

enum BenchError: Error, CustomStringConvertible {
    case usage
    case noVideoTrack(String)

    var description: String {
        switch self {
        case .usage:
            "Usage : pushup-bench <manifest.json> [--csv <dossier>] [--fps 30] [--min-accuracy 0.95]"
        case .noVideoTrack(let f):
            "Pas de piste vidéo dans \(f)"
        }
    }
}

func orientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
    let degrees = Int((atan2(transform.b, transform.a) * 180 / .pi).rounded())
    switch degrees {
    case 90: return .right
    case -90, 270: return .left
    case 180, -180: return .down
    default: return .up
    }
}

func fmt(_ v: Double?, _ digits: Int = 1) -> String {
    guard let v else { return "" }
    return String(format: "%.\(digits)f", v)
}

func describe(_ events: [RepCounterEvent]) -> String {
    events.map { event in
        switch event {
        case .ready: return "ready"
        case .paused(let r): return "paused:\(r.rawValue)"
        case .rep(let r):
            let faults = r.allFaults.map(\.rawValue).joined(separator: "+")
            return (r.isValid ? "valid" : "rejected") + (faults.isEmpty ? "" : "(\(faults))")
        }
    }.joined(separator: " ")
}

func run(video: Manifest.Video, baseURL: URL, options: Options) async throws -> VideoResult {
    let url = URL(fileURLWithPath: video.file, relativeTo: baseURL)
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
        throw BenchError.noVideoTrack(video.file)
    }
    let transform = try await track.load(.preferredTransform)
    let imageOrientation = orientation(for: transform)

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    )
    output.alwaysCopiesSampleData = false
    reader.add(output)
    reader.startReading()

    let detector = VisionPoseDetector()
    var pipeline = PushUpPipeline(strictness: video.strictness ?? .standard)
    var csv = "t,persons,side,elbow,alignment,tilt,knee,shoulder_h,horizontal,phase,valid,rejected,events\n"
    var lastProcessed = -Double.infinity
    var frames = 0
    let clock = ContinuousClock()
    let start = clock.now

    while let sample = output.copyNextSampleBuffer() {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
        let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        if t - lastProcessed < (1 / options.targetFPS) * 0.9 { continue }
        lastProcessed = t
        frames += 1

        let detection = try detector.detect(pixelBuffer: pixelBuffer, orientation: imageOrientation, timestamp: t)
        let out = pipeline.process(detection.frame, at: t)

        if options.csvDirectory != nil {
            let m = out.metrics
            csv += [
                fmt(t, 3), "\(detection.personCount)", m?.side.rawValue ?? "",
                fmt(m?.elbowAngle), fmt(m?.alignmentDeviation), fmt(m?.bodyTilt), fmt(m?.kneeAngle),
                fmt(m?.normalizedShoulderHeight, 3), out.isHorizontal ? "1" : "0", out.phase.rawValue,
                "\(out.validCount)", "\(out.rejectedCount)", describe(out.events),
            ].joined(separator: ",") + "\n"
        }
    }
    if reader.status == .failed, let error = reader.error { throw error }

    let elapsed = clock.now - start
    let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18

    if let dir = options.csvDirectory {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = (video.file as NSString).deletingPathExtension.replacingOccurrences(of: "/", with: "_")
        try csv.write(to: dir.appendingPathComponent(name + ".csv"), atomically: true, encoding: .utf8)
    }

    return VideoResult(
        name: video.file,
        expectedValid: video.expectedValid,
        countedValid: pipeline.counter.validCount,
        expectedRejected: video.expectedRejected,
        countedRejected: pipeline.counter.rejectedCount,
        frames: frames,
        processingFPS: seconds > 0 ? Double(frames) / seconds : 0
    )
}

@main
struct Bench {
    static func main() async {
        let options: Options
        do {
            options = try Options(arguments: CommandLine.arguments)
        } catch {
            print(error)
            exit(2)
        }

        let manifestURL = URL(fileURLWithPath: options.manifestPath)
        let manifest: Manifest
        do {
            manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
        } catch {
            print("Manifeste illisible : \(error)")
            exit(2)
        }
        let baseURL = manifestURL.deletingLastPathComponent()

        var results: [VideoResult] = []
        for video in manifest.videos {
            do {
                results.append(try await run(video: video, baseURL: baseURL, options: options))
            } catch {
                results.append(VideoResult(
                    name: video.file, expectedValid: video.expectedValid, countedValid: 0,
                    expectedRejected: video.expectedRejected, countedRejected: 0,
                    frames: 0, processingFPS: 0, error: "\(error)"
                ))
            }
        }

        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s : s + String(repeating: " ", count: n - s.count) }
        print(pad("Vidéo", 36) + pad("Valides (att./compt.)", 24) + pad("Rejetées (att./compt.)", 24) + "Images  img/s")
        for r in results {
            if let error = r.error {
                print(pad(r.name, 36) + "ERREUR : \(error)")
                continue
            }
            let mark = r.absoluteError == 0 ? "✓" : "✗"
            let rejected = "\(r.expectedRejected.map(String.init) ?? "-") / \(r.countedRejected)"
            print(
                pad(r.name, 36) + pad("\(mark) \(r.expectedValid) / \(r.countedValid)", 24)
                    + pad(rejected, 24) + pad("\(r.frames)", 8) + fmt(r.processingFPS, 0)
            )
        }

        let ok = results.filter { $0.error == nil }
        let totalExpected = ok.map(\.expectedValid).reduce(0, +)
        let totalError = ok.map(\.absoluteError).reduce(0, +)
        let accuracy = totalExpected > 0 ? max(0, 1 - Double(totalError) / Double(totalExpected)) : 0
        let exact = ok.filter { $0.absoluteError == 0 }.count
        print("")
        print("Précision du comptage : \(fmt(accuracy * 100))% (erreur cumulée \(totalError) sur \(totalExpected) pompes)")
        print("Vidéos exactes : \(exact) / \(results.count)")

        let failed = results.contains { $0.error != nil } || accuracy < options.minAccuracy
        exit(failed ? 1 : 0)
    }
}
#else
@main
struct Bench {
    static func main() {
        print("pushup-bench nécessite macOS (framework Vision).")
    }
}
#endif
