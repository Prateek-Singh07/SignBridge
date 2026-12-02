//
//  HandPoseProcessor.swift
//  SignBridge_1
//
//  Created by KIET2 on 23/10/26.
//

import AVFoundation
import Combine
import CoreGraphics
import Foundation
import Vision

/// Processes camera video frames with Vision framework to detect hand landmarks
/// and evaluate pose matches.
final class HandPoseProcessor: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum RecognitionTarget {
        case practice(PracticeCharacter, attemptID: UUID)
        case legacy(ISLLetter)
    }

    // MARK: - Published UI State (MainActor)

    @Published private(set) var landmarks: [String: HandLandmark] = [:]
    @Published private(set) var detectedHands: [DetectedHand] = []
    @Published private(set) var multiHandPose: MultiHandPose = .empty
    @Published private(set) var matchResult: PoseMatchResult = .noHand
    @Published private(set) var practiceFeedback: ISLPracticeFeedback = .noHand
    #if DEBUG
    struct PracticeDiagnostic {
        let character: PracticeCharacter
        let attemptID: UUID
        let matcher: String
        let observations: Int
        let readableHands: Int
        let frameNumber: Int
        let timestamp: TimeInterval
        let frameSize: CGSize
        let result: ISLPracticeFrame
        let overlapEvidence: String?
    }

    static let showsPracticeDiagnostic = ProcessInfo.processInfo.arguments.contains("--recognition-debug")
    @Published private(set) var practiceDiagnostic: PracticeDiagnostic?
    private var diagnosticFrameNumber = 0
    private let overlapEvidence = ISLOverlapEvidence()
    private var frameOverlapEvidence: String?
    #endif
    let practiceConfirmations = PassthroughSubject<ISLPracticeConfirmation, Never>()
    @Published private(set) var videoDimensions: CGSize = CGSize(width: 720, height: 1280)

    // MARK: - Properties

    let processingQueue = DispatchQueue(label: "com.signbridge.videoDataQueue", qos: .userInitiated)
    private var isProcessingFrame = false
    private let debouncer = MatchDebouncer()
    private let motionTracker = HandMotionTracker()
    private var requestedTarget: RecognitionTarget?
    private var generation = 0

    // The capture queue owns the evaluator and its active target.
    private var captureTarget: RecognitionTarget?
    private var captureGeneration = 0
    private var practiceEvaluation: ISLPracticeEvaluation?
    private let faceRequest = VNDetectFaceLandmarksRequest()
    private var frameFace: ISLFaceGeometry?

    private let handPoseRequest: VNDetectHumanHandPoseRequest = {
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        return request
    }()

    // Internal state for stable hand identification across frames (accessed on processingQueue)
    private struct TrackedState {
        var id: Int
        var chirality: HandChirality
        var wristLocation: CGPoint?
    }
    private var trackedHands: [TrackedState] = []

    private struct RawHandData {
        let landmarks: [String: HandLandmark]
        let wrist: CGPoint?
        let chirality: HandChirality
        let confidence: Float
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // Drop frames while previous frame is still being processed
        guard !isProcessingFrame else { return }
        isProcessingFrame = true

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            isProcessingFrame = false
            return
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let frameSize = CGSize(width: CGFloat(width), height: CGFloat(height))

        // The capture connection already rotated and mirrored this buffer to match the preview.
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let time = timestamp.isFinite ? timestamp : ProcessInfo.processInfo.systemUptime
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        frameFace = nil
        #if DEBUG
        frameOverlapEvidence = nil
        #endif
        do {
            try handler.perform([handPoseRequest])
            if case .practice(let character, _) = captureTarget, character.alphabetLetter == .i {
                // A failed face request must never interrupt the existing hand/skeleton pipeline.
                if (try? handler.perform([faceRequest])) != nil,
                   let faces = faceRequest.results, faces.count == 1, let face = faces.first,
                   face.confidence >= 0.75, abs(face.yaw?.doubleValue ?? 0) < 0.40,
                   let landmarks = face.landmarks {
                    func center(_ region: VNFaceLandmarkRegion2D?) -> CGPoint? {
                        guard let region, region.pointCount > 0 else { return nil }
                        let points = region.normalizedPoints
                        let x = (0..<region.pointCount).reduce(CGFloat.zero) { $0 + points[$1].x } / CGFloat(region.pointCount)
                        let y = (0..<region.pointCount).reduce(CGFloat.zero) { $0 + points[$1].y } / CGFloat(region.pointCount)
                        return CGPoint(x: face.boundingBox.minX + CGFloat(x) * face.boundingBox.width,
                                       y: face.boundingBox.minY + CGFloat(y) * face.boundingBox.height)
                    }
                    if let nose = center(landmarks.nose), let mouth = center(landmarks.outerLips),
                       let left = center(landmarks.leftEye), let right = center(landmarks.rightEye) {
                        frameFace = ISLFaceGeometry(bounds: face.boundingBox, nose: nose, mouth: mouth,
                                                    leftEye: left, rightEye: right)
                    }
                }
            }

            let observations = handPoseRequest.results ?? []
            #if DEBUG
            if Self.showsPracticeDiagnostic, case .practice(let character, _) = captureTarget,
               let letter = character.alphabetLetter, letter == .s || letter == .w {
                frameOverlapEvidence = overlapEvidence.inspect(handler: handler, observations: observations,
                                                               letter: letter, size: frameSize, at: time)
            }
            #endif
            if observations.isEmpty {
                trackedHands.removeAll()
                publish(pose: .empty, frameSize: frameSize, at: time)
            } else {
                processObservations(observations, frameSize: frameSize, at: time)
            }
        } catch {
            trackedHands.removeAll()
            publish(pose: .empty, frameSize: frameSize, at: time, canReadLandmarks: false)
        }

        isProcessingFrame = false
    }

    // MARK: - Observation Handling

    private func processObservations(
        _ observations: [VNHumanHandPoseObservation], frameSize: CGSize, at time: TimeInterval
    ) {
        // Cap to at most 2 observations
        let validObservations = Array(observations.prefix(2))

        var rawHands: [RawHandData] = []
        for obs in validObservations {
            let extracted = extractLandmarks(from: obs)
            let wrist = extracted["wrist"]?.point ?? centroid(from: extracted)
            let chirality: HandChirality
            switch obs.chirality {
            case .left:
                chirality = .left
            case .right:
                chirality = .right
            default:
                chirality = .unknown
            }
            let avgConfidence: Float
            if !extracted.isEmpty {
                let sum = extracted.values.reduce(0.0) { $0 + $1.confidence }
                avgConfidence = sum / Float(extracted.count)
            } else {
                avgConfidence = 0
            }

            rawHands.append(RawHandData(
                landmarks: extracted,
                wrist: wrist,
                chirality: chirality,
                confidence: avgConfidence
            ))
        }

        let activeRawHands = rawHands.filter { !$0.landmarks.isEmpty }
        guard !activeRawHands.isEmpty else {
            trackedHands.removeAll()
            publish(pose: .empty, frameSize: frameSize, at: time,
                    canReadLandmarks: false, observationCount: observations.count)
            return
        }

        let pose = MultiHandPose(hands: assignStableHands(from: activeRawHands))
        publish(pose: pose, frameSize: frameSize, at: time,
                canReadLandmarks: pose.handCount == observations.count, observationCount: observations.count)
    }

    // MARK: - Stable Hand Assignment

    private func assignStableHands(from rawHands: [RawHandData]) -> [DetectedHand] {
        if rawHands.count == 1 {
            let raw = rawHands[0]
            let stableId: Int
            if let existing = trackedHands.first {
                stableId = existing.id
            } else {
                stableId = (raw.chirality == .left) ? 2 : 1
            }
            let finalChirality = (raw.chirality != .unknown) ? raw.chirality : (trackedHands.first(where: { $0.id == stableId })?.chirality ?? .unknown)
            trackedHands = [TrackedState(id: stableId, chirality: finalChirality, wristLocation: raw.wrist)]

            return [
                DetectedHand(
                    id: stableId,
                    chirality: finalChirality,
                    landmarks: raw.landmarks,
                    wristLocation: raw.wrist,
                    confidence: raw.confidence
                )
            ]
        }

        let rawA = rawHands[0]
        let rawB = rawHands[1]

        let idA: Int
        let idB: Int
        let chirA: HandChirality
        let chirB: HandChirality

        if trackedHands.count == 2 {
            let t0 = trackedHands[0]
            let t1 = trackedHands[1]

            func cost(_ raw: RawHandData, _ tracked: TrackedState) -> CGFloat {
                var d: CGFloat = 0.5
                if let w1 = raw.wrist, let w2 = tracked.wristLocation {
                    d = hypot(w1.x - w2.x, w1.y - w2.y)
                }
                if raw.chirality != .unknown && tracked.chirality != .unknown && raw.chirality != tracked.chirality {
                    d += 1.0
                }
                return d
            }

            let pairing1Cost = cost(rawA, t0) + cost(rawB, t1)
            let pairing2Cost = cost(rawA, t1) + cost(rawB, t0)

            if pairing1Cost <= pairing2Cost {
                idA = t0.id
                idB = t1.id
                chirA = (rawA.chirality != .unknown) ? rawA.chirality : t0.chirality
                chirB = (rawB.chirality != .unknown) ? rawB.chirality : t1.chirality
            } else {
                idA = t1.id
                idB = t0.id
                chirA = (rawA.chirality != .unknown) ? rawA.chirality : t1.chirality
                chirB = (rawB.chirality != .unknown) ? rawB.chirality : t0.chirality
            }
        } else if trackedHands.count == 1 {
            let t0 = trackedHands[0]
            let distA = (rawA.wrist != nil && t0.wristLocation != nil) ? hypot(rawA.wrist!.x - t0.wristLocation!.x, rawA.wrist!.y - t0.wristLocation!.y) : 0.5
            let distB = (rawB.wrist != nil && t0.wristLocation != nil) ? hypot(rawB.wrist!.x - t0.wristLocation!.x, rawB.wrist!.y - t0.wristLocation!.y) : 0.5

            if distA <= distB {
                idA = t0.id
                idB = (t0.id == 1) ? 2 : 1
                chirA = (rawA.chirality != .unknown) ? rawA.chirality : t0.chirality
                chirB = rawB.chirality
            } else {
                idB = t0.id
                idA = (t0.id == 1) ? 2 : 1
                chirB = (rawB.chirality != .unknown) ? rawB.chirality : t0.chirality
                chirA = rawA.chirality
            }
        } else {
            // First detection of 2 hands
            if rawA.chirality == .right || rawB.chirality == .left {
                idA = (rawA.chirality == .left) ? 2 : 1
                idB = (idA == 1) ? 2 : 1
            } else if rawA.chirality == .left || rawB.chirality == .right {
                idA = 2
                idB = 1
            } else {
                let xA = rawA.wrist?.x ?? 0.0
                let xB = rawB.wrist?.x ?? 1.0
                if xA <= xB {
                    idA = 1
                    idB = 2
                } else {
                    idA = 2
                    idB = 1
                }
            }
            chirA = rawA.chirality
            chirB = rawB.chirality
        }

        let handA = DetectedHand(id: idA, chirality: chirA, landmarks: rawA.landmarks, wristLocation: rawA.wrist, confidence: rawA.confidence)
        let handB = DetectedHand(id: idB, chirality: chirB, landmarks: rawB.landmarks, wristLocation: rawB.wrist, confidence: rawB.confidence)

        trackedHands = [
            TrackedState(id: idA, chirality: chirA, wristLocation: rawA.wrist),
            TrackedState(id: idB, chirality: chirB, wristLocation: rawB.wrist)
        ].sorted(by: { $0.id < $1.id })

        return [handA, handB].sorted(by: { $0.id < $1.id })
    }

    private func centroid(from landmarks: [String: HandLandmark]) -> CGPoint? {
        guard !landmarks.isEmpty else { return nil }
        var sumX: CGFloat = 0
        var sumY: CGFloat = 0
        for lm in landmarks.values {
            sumX += lm.point.x
            sumY += lm.point.y
        }
        return CGPoint(x: sumX / CGFloat(landmarks.count), y: sumY / CGFloat(landmarks.count))
    }

    private func publish(
        pose: MultiHandPose, frameSize: CGSize, at time: TimeInterval,
        canReadLandmarks: Bool = true, observationCount: Int = 0
    ) {
        let practice: ISLPracticeFeedback
        let legacy: PoseMatchResult
        var confirmation: ISLPracticeConfirmation?
        #if DEBUG
        var diagnostic: PracticeDiagnostic?
        #endif
        switch captureTarget {
        case .practice:
            let result = practiceEvaluation?.evaluate(
                pose: pose, frameSize: frameSize, at: time, canReadLandmarks: canReadLandmarks, face: frameFace
            )
            practice = result?.feedback ?? .noHand
            confirmation = result?.confirmation
            legacy = .noHand
            #if DEBUG
            if Self.showsPracticeDiagnostic, let target = practiceEvaluation?.target, let result {
                diagnosticFrameNumber += 1
                diagnostic = PracticeDiagnostic(
                    character: target.character, attemptID: target.attemptID,
                    matcher: ISLHandPoseMatcher.matcherName(for: target.character),
                    observations: observationCount, readableHands: pose.handCount,
                    frameNumber: diagnosticFrameNumber, timestamp: time, frameSize: frameSize, result: result,
                    overlapEvidence: frameOverlapEvidence
                )
            }
            #endif
        case .legacy(let letter):
            if !pose.isEmpty { motionTracker.update(multiHandPose: pose) }
            legacy = debouncer.process(rawResult: LegacyASLHandPoseMatcher.evaluate(
                multiHandPose: pose, for: letter, motionTracker: motionTracker
            ))
            practice = .noHand
        case nil:
            legacy = .noHand
            practice = .noHand
        }
        let frameGeneration = captureGeneration
        let confirmed = confirmation
        #if DEBUG
        let frameDiagnostic = diagnostic
        #endif
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == frameGeneration else { return }
            if self.videoDimensions != frameSize { self.videoDimensions = frameSize }
            if self.detectedHands != pose.hands { self.detectedHands = pose.hands }
            if self.multiHandPose != pose { self.multiHandPose = pose }
            let primaryLandmarks = pose.primaryHand?.landmarks ?? [:]
            if self.landmarks != primaryLandmarks { self.landmarks = primaryLandmarks }
            if self.matchResult != legacy { self.matchResult = legacy }
            if self.practiceFeedback != practice { self.practiceFeedback = practice }
            #if DEBUG
            self.practiceDiagnostic = frameDiagnostic
            #endif
            if let confirmed { self.practiceConfirmations.send(confirmed) }
        }
    }

    private func extractLandmarks(from observation: VNHumanHandPoseObservation) -> [String: HandLandmark] {
        var result: [String: HandLandmark] = [:]

        let jointMappings: [(VNHumanHandPoseObservation.JointName, String)] = [
            (.wrist, "wrist"),
            (.thumbCMC, "thumb_cmc"),
            (.thumbMP, "thumb_mp"),
            (.thumbIP, "thumb_ip"),
            (.thumbTip, "thumb_tip"),
            (.indexMCP, "index_mcp"),
            (.indexPIP, "index_pip"),
            (.indexDIP, "index_dip"),
            (.indexTip, "index_tip"),
            (.middleMCP, "middle_mcp"),
            (.middlePIP, "middle_pip"),
            (.middleDIP, "middle_dip"),
            (.middleTip, "middle_tip"),
            (.ringMCP, "ring_mcp"),
            (.ringPIP, "ring_pip"),
            (.ringDIP, "ring_dip"),
            (.ringTip, "ring_tip"),
            (.littleMCP, "little_mcp"),
            (.littlePIP, "little_pip"),
            (.littleDIP, "little_dip"),
            (.littleTip, "little_tip")
        ]

        for (jointName, key) in jointMappings {
            if let point = try? observation.recognizedPoint(jointName), point.confidence >= 0.35 {
                result[key] = HandLandmark(
                    name: key,
                    point: point.location,
                    confidence: point.confidence
                )
            }
        }

        return result
    }

    func setRecognitionTarget(_ target: RecognitionTarget) {
        requestedTarget = target
        resetMatch()
    }

    func evaluateLegacyQuizAnswer(for letter: ISLLetter) -> PoseMatchResult {
        let pose = multiHandPose
        return processingQueue.sync {
            LegacyASLHandPoseMatcher.evaluate(multiHandPose: pose, for: letter, motionTracker: motionTracker)
        }
    }

    func resetMatch() {
        generation += 1
        let newGeneration = generation
        let target = requestedTarget
        matchResult = .noHand
        practiceFeedback = .noHand
        #if DEBUG
        practiceDiagnostic = nil
        #endif
        processingQueue.async { [weak self] in
            guard let self else { return }
            self.captureTarget = target
            self.captureGeneration = newGeneration
            #if DEBUG
            self.diagnosticFrameNumber = 0
            self.overlapEvidence.reset()
            self.frameOverlapEvidence = nil
            #endif
            self.debouncer.reset()
            self.motionTracker.reset()
            if case .practice(let character, let attemptID) = target {
                self.practiceEvaluation = ISLPracticeEvaluation(character: character, attemptID: attemptID)
            } else {
                self.practiceEvaluation = nil
            }
            self.trackedHands.removeAll()
        }
    }
}

