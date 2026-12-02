import CoreGraphics
import Foundation

enum ISLPracticeFeedback: Equatable {
    case noHand, evaluating, holdSteady, correct, unsupported
    case incorrect(String), cannotVerify(String)
}

struct ISLPracticeEvaluation {
    let target: ISLPracticeConfirmation
    private let sensitivity: ISLRecognitionSensitivity
    private var stabilizer: ISLFeedbackStabilizer
    private var cheekApproach = ISLCheekApproach()

    init(
        character: PracticeCharacter, attemptID: UUID,
        sensitivity: ISLRecognitionSensitivity = .practiceDefault
    ) {
        target = ISLPracticeConfirmation(character: character, attemptID: attemptID)
        self.sensitivity = sensitivity
        stabilizer = ISLFeedbackStabilizer(sensitivity: sensitivity)
    }

    mutating func evaluate(
        pose: MultiHandPose, frameSize: CGSize, at time: TimeInterval, canReadLandmarks: Bool = true,
        face: ISLFaceGeometry? = nil
    ) -> ISLPracticeFrame {
        var score: CGFloat?
        var assessment = canReadLandmarks || !ISLHandPoseMatcher.supports(target.character)
            ? ISLHandPoseMatcher.assess(target.character, pose: pose, frameSize: frameSize, sensitivity: sensitivity) { score = $0 }
            : .uncertain("Keep your hands in clear view of the camera.")
        if target.character.alphabetLetter == .i {
            if !canReadLandmarks { cheekApproach = ISLCheekApproach() }
            assessment = canReadLandmarks
                ? cheekApproach.assess(pose: pose, size: frameSize, face: face, at: time)
                : .uncertain("Keep the pointing hand and your face visible.")
        }
        let wasCorrect = stabilizer.feedback == .correct
        let feedback = stabilizer.update(assessment, pose: pose, frameSize: frameSize, at: time)
        return ISLPracticeFrame(
            feedback: feedback,
            confirmation: feedback == .correct && !wasCorrect ? target : nil,
            assessment: stabilizer.lastAssessment,
            score: score,
            acceptedFrames: stabilizer.acceptedFrames
        )
    }
}

struct ISLPracticeFrame {
    let feedback: ISLPracticeFeedback
    let confirmation: ISLPracticeConfirmation?
    let assessment: ISLHandPoseMatcher.Assessment
    let score: CGFloat?
    let acceptedFrames: Int
}

/// Confirms a match only after multiple steady observations.
struct ISLFeedbackStabilizer {
    static let requiredFrames = 8
    private let sensitivity: ISLRecognitionSensitivity
    private(set) var feedback: ISLPracticeFeedback = .noHand
    private(set) var lastAssessment: ISLHandPoseMatcher.Assessment = .noHand
    private var candidate: ISLHandPoseMatcher.Assessment?
    private var frames = 0
    private var startedAt: TimeInterval = 0
    private var previousTimestamp: TimeInterval?
    private var anchors: [Anchor] = []
    private var previousFrameSize: CGSize?
    private var unverifiedFrames = 0
    private var recentGuidance: [ISLHandPoseMatcher.Assessment] = []
    private var lastHintAt: TimeInterval?
    private var bridgedFrames = 0
    private var justBridged = false
    var acceptedFrames: Int { candidate == .matching ? min(frames, Self.requiredFrames) : 0 }

    init(sensitivity: ISLRecognitionSensitivity = .practiceDefault) {
        self.sensitivity = sensitivity
    }

    mutating func update(
        _ observed: ISLHandPoseMatcher.Assessment,
        pose: MultiHandPose,
        frameSize: CGSize,
        at time: TimeInterval
    ) -> ISLPracticeFeedback {
        let currentAnchors = observed == .matching ? Anchor.make(from: pose, frameSize: frameSize, previous: anchors) : []
        let assessment: ISLHandPoseMatcher.Assessment =
            observed == .matching && (currentAnchors.isEmpty || currentAnchors.count != pose.handCount)
            ? .uncertain("Keep the index fingertips and knuckles visible while holding the sign.")
            : observed
        lastAssessment = assessment
        let lostAnchor = assessment == .matching && candidate == .matching && (
            anchors.count != currentAnchors.count ||
            zip(anchors, currentAnchors).contains { $0.hasMoved(from: $1) }
        )
        let interrupted = previousTimestamp.map { time <= $0 || time - $0 > 0.28 } ?? true
        if sensitivity != .strict, feedback != .correct, candidate == .matching,
           bridgedFrames < 2, !justBridged, !interrupted, previousFrameSize == frameSize,
           !anchors.isEmpty, pose.hands.map(\.id).sorted() == anchors.map(\.id) {
            switch assessment {
            case .close, .uncertain:
                // Skip an isolated noisy frame. It contributes no matching evidence.
                previousTimestamp = time
                justBridged = true
                bridgedFrames += 1
                return feedback
            default:
                break
            }
        }
        justBridged = false
        // A brief borderline reading can retain an existing confirmation. Only matching frames
        // can earn the initial confirmation, and a second close frame can show a correction.
        if case .close = assessment, feedback == .correct, candidate == .matching,
           unverifiedFrames == 0, !interrupted, previousFrameSize == frameSize {
            previousTimestamp = time
            unverifiedFrames = 1
            recentGuidance = [assessment]
            return feedback
        }

        if previousTimestamp.map({ time <= $0 || time - $0 > 0.85 }) ?? true {
            recentGuidance.removeAll()
            lastHintAt = nil
            feedback = .noHand
        }
        if interrupted || previousFrameSize != frameSize || lostAnchor || candidate != assessment {
            candidate = assessment
            startedAt = time
            frames = 0
            anchors = currentAnchors
            bridgedFrames = 0
        }
        previousTimestamp = time
        previousFrameSize = frameSize
        frames += 1
        unverifiedFrames = assessment == .matching ? 0 : unverifiedFrames + 1
        if feedback == .correct, unverifiedFrames >= 3 {
            feedback = .evaluating
        }

        switch assessment {
        case .unsupported:
            recentGuidance.removeAll()
            feedback = .unsupported
        case .noHand:
            recentGuidance.removeAll()
            if frames >= 2 || interrupted {
                feedback = .noHand
                lastHintAt = nil
            }
        case .matching:
            recentGuidance.removeAll()
            lastHintAt = nil
            if frames >= Self.requiredFrames, time - startedAt >= 0.32 {
                feedback = .correct
            } else if lostAnchor || feedback == .correct || feedback == .holdSteady || frames >= 2 {
                feedback = .holdSteady
            } else {
                feedback = .evaluating
            }
        case .incorrect, .close, .uncertain:
            updateGuidance(assessment, at: time)
        }
        return feedback
    }

    /// Vote on the type of guidance across recent frames even if individual hints vary.
    private mutating func updateGuidance(_ assessment: ISLHandPoseMatcher.Assessment, at time: TimeInterval) {
        recentGuidance.append(assessment)
        if recentGuidance.count > 3 { recentGuidance.removeFirst() }
        if feedback == .noHand || feedback == .holdSteady { feedback = .evaluating }
        if let lastHintAt, time - lastHintAt < 0.25 { return }

        let corrections = recentGuidance.compactMap { frame -> String? in
            switch frame {
            case .incorrect(let hint), .close(let hint): return hint
            default: return nil
            }
        }
        let uncertainties = recentGuidance.compactMap { frame -> String? in
            if case .uncertain(let hint) = frame { return hint }
            return nil
        }
        let hints = corrections.count >= 2 ? corrections : uncertainties
        guard hints.count >= 2, let latest = hints.last else { return }
        let hint = hints.first { candidate in hints.filter { $0 == candidate }.count >= 2 } ?? latest
        let next: ISLPracticeFeedback = corrections.count >= 2 ? .incorrect(hint) : .cannotVerify(hint)
        if feedback != next {
            feedback = next
            lastHintAt = time
        }
    }

    private struct Anchor {
        enum Origin { case wrist, indexBase, indexJoint }
        enum TrackedPoint { case tip, distal }

        let id: Int
        let origin: Origin
        let trackedPoint: TrackedPoint
        let base: CGPoint
        let index: CGPoint
        let scale: CGFloat

        func hasMoved(from other: Anchor) -> Bool {
            let limit = scale * 0.24
            return id != other.id || origin != other.origin || trackedPoint != other.trackedPoint
                || hypot(base.x - other.base.x, base.y - other.base.y) > limit
                || hypot(index.x - other.index.x, index.y - other.index.y) > limit
        }

        static func make(from pose: MultiHandPose, frameSize: CGSize, previous: [Anchor]) -> [Anchor] {
            pose.hands.sorted { $0.id < $1.id }.compactMap { hand in
                func point(_ key: String) -> CGPoint? {
                    guard let joint = hand.landmarks[key], joint.confidence >= 0.50,
                          joint.point.x.isFinite, joint.point.y.isFinite else { return nil }
                    return CGPoint(x: joint.point.x * frameSize.width, y: joint.point.y * frameSize.height)
                }
                let oldAnchor = previous.first { $0.id == hand.id }
                let tip = point("index_tip")
                let distal = point("index_dip")
                let trackDistal = distal != nil && (tip == nil || oldAnchor?.trackedPoint == .distal)
                guard let index = trackDistal ? distal : tip else { return nil }
                let trackedPoint: TrackedPoint = trackDistal ? .distal : .tip
                let minimumScale = 0.025 * min(frameSize.width, frameSize.height)
                func anchor(_ origin: Origin, base: CGPoint?, end: CGPoint?, scaleFactor: CGFloat = 1) -> Anchor? {
                    guard let base, let end else { return nil }
                    let scale = scaleFactor * base.distance(to: end)
                    guard scale >= minimumScale else { return nil }
                    return Anchor(id: hand.id, origin: origin, trackedPoint: trackedPoint,
                                  base: base, index: index, scale: scale)
                }
                // The matcher may have enough visible finger geometry even when the palm is occluded.
                let available = [
                    anchor(.wrist, base: point("wrist"), end: point("middle_mcp")),
                    anchor(.indexBase, base: point("index_mcp"), end: index),
                    anchor(.indexJoint, base: point("index_pip"), end: index, scaleFactor: trackDistal ? 3 : 2)
                ].compactMap { $0 }
                return available.first { $0.origin == oldAnchor?.origin } ?? available.first
            }
        }
    }
}
