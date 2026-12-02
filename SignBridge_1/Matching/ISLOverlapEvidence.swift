#if DEBUG
import CoreGraphics
import CoreML
import Foundation
import Vision

/// Research evidence only. Never returns a match or a practice confirmation.
/// Used only for S/W with --recognition-debug; no frames are saved or uploaded.
final class ISLOverlapEvidence {
    private let cropRequest = VNDetectHumanHandPoseRequest()
    private var imageRequest: VNCoreMLRequest?
    private var modelStatus = "image model not supplied"
    private var initialized = false
    private var frame = 0
    private var previous: (time: TimeInterval, separation: CGFloat)?
    private var lastImage = "image not sampled"
    private var lastCrop = "crop not sampled"
    private var history: [(time: TimeInterval, separation: CGFloat?, visible: Int)] = []
    private var previousSize: CGSize?

    func reset() {
        frame = 0; previous = nil
        lastImage = "image not sampled"; lastCrop = "crop not sampled"
        history.removeAll(); previousSize = nil
    }

    private func loadModel() {
        guard !initialized else { return }
        initialized = true
        cropRequest.maximumHandCount = 2
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "--sw-model"), args.indices.contains(flag + 1) else { return }
        do {
            let path = URL(fileURLWithPath: args[flag + 1])
            let compiled = path.pathExtension == "mlmodelc" ? path : try MLModel.compileModel(at: path)
            let config = MLModelConfiguration(); config.computeUnits = .all
            let model = try VNCoreMLModel(for: MLModel(contentsOf: compiled, configuration: config))
            imageRequest = VNCoreMLRequest(model: model)
            imageRequest?.imageCropAndScaleOption = .centerCrop
            modelStatus = "experimental image model"
        } catch { modelStatus = "image model failed to load" }
    }

    func inspect(handler: VNImageRequestHandler, observations: [VNHumanHandPoseObservation],
                 letter: ISLLetter, size: CGSize, at time: TimeInterval) -> String {
        loadModel()
        frame += 1
        if previousSize != size || history.last.map({ time <= $0.time || time - $0.time > 0.28 }) ?? false {
            history.removeAll(); previous = nil
        }
        previousSize = size
        let joints: [VNHumanHandPoseObservation.JointName] = letter == .s
            ? [.littleMCP, .littlePIP, .littleDIP, .littleTip]
            : [.indexMCP, .indexPIP, .indexDIP, .indexTip, .middleMCP, .middlePIP, .middleDIP, .middleTip,
               .ringMCP, .ringPIP, .ringDIP, .ringTip, .littleMCP, .littlePIP, .littleDIP, .littleTip]
        func visible(_ hands: [VNHumanHandPoseObservation]) -> String {
            hands.map { hand in String(joints.filter { (try? hand.recognizedPoint($0).confidence) ?? 0 >= 0.50 }.count) }
                .joined(separator: "/")
        }
        let palms = observations.compactMap { hand -> CGPoint? in
            guard let wrist = try? hand.recognizedPoint(.wrist), wrist.confidence >= 0.50 else { return nil }
            return CGPoint(x: wrist.x * size.width, y: wrist.y * size.height)
        }
        var motion = "approach unavailable"
        var currentSeparation: CGFloat?
        if palms.count == 2 {
            let separation = palms[0].distance(to: palms[1]) / min(size.width, size.height)
            currentSeparation = separation
            if let old = previous, time > old.time, time - old.time < 0.28 {
                motion = String(format: "palm separation %.3f, delta %+.3f", Double(separation), Double(separation - old.separation))
            }
            previous = (time, separation)
        } else { previous = nil }
        let count = observations.reduce(0) { total, hand in
            total + joints.filter { (try? hand.recognizedPoint($0).confidence) ?? 0 >= 0.50 }.count
        }
        history.append((time, currentSeparation, count))
        history.removeAll { time - $0.time > 1 }
        if history.count > 60 { history.removeFirst(history.count - 60) }
        let loss = max(0, (history.map(\.visible).max() ?? count) - count)
        motion += "; history \(history.count) frames, visible-joint loss \(loss)"
        if frame % 6 == 1 {
            // A second, tightly framed detection may recover visible small joints. It
            // never replaces the original observations used by the skeleton or matcher.
            let points = observations.flatMap { hand in
                ((try? hand.recognizedPoints(.all)) ?? [:]).values.filter { $0.confidence >= 0.50 }.map(\.location)
            }
            if let first = points.first {
                let box = points.reduce(CGRect(origin: first, size: .zero)) {
                    $0.union(CGRect(x: $1.x, y: $1.y, width: 0.0001, height: 0.0001))
                }.insetBy(dx: -0.08, dy: -0.08).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                if box.width > 0.05, box.height > 0.05 {
                    cropRequest.regionOfInterest = box
                    if (try? handler.perform([cropRequest])) != nil {
                        let hands = cropRequest.results ?? []
                        lastCrop = "crop \(hands.count) hands, visible joints \(visible(hands))/\(joints.count)"
                    } else { lastCrop = "crop request failed" }
                }
            } else { lastCrop = "crop unavailable" }
            if let request = imageRequest {
                if (try? handler.perform([request])) != nil,
                   let top = (request.results as? [VNClassificationObservation])?.first {
                    lastImage = String(format: "image %@ %.3f (uncalibrated)", top.identifier, Double(top.confidence))
                } else { lastImage = "image inference failed" }
            }
        }
        return "S/W research: full joints \(visible(observations))/\(joints.count); \(lastCrop); \(motion); \(modelStatus); \(lastImage). Hook/interlacing unverified; no completion."
    }
}
#endif
