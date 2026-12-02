import CoreGraphics
import Foundation

extension ISLMatchingChecks {
    /// Photograph-derived points test Y's geometry. I's constructed sequence tests state
    /// transitions only; it is deliberately not evidence of real-person recognition.
    static func checkFinalLetterPairs() throws {
        checkCheekSequence()
        struct Sample: Decodable {
            let label: String, item: String
            let width: Int, height: Int
            let hands: [[String: [Double]]]
            var size: CGSize { CGSize(width: width, height: height) }
            var pose: MultiHandPose {
                MultiHandPose(hands: hands.enumerated().map { index, raw in
                    let joints = raw.mapValues { HandLandmark(name: "", point: CGPoint(x: $0[0], y: $0[1]), confidence: Float($0[2])) }
                    return DetectedHand(id: index + 1, chirality: .unknown, landmarks: joints,
                                        wristLocation: joints["wrist"]?.point, confidence: 1)
                })
            }
        }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/isl-final-letter-poses.json")
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: url))
        let suite = "signbridge-final-letters-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = PracticeProgressStore(defaults: defaults)
        for sample in samples where sample.label == "Y" {
            for target in [PracticeCharacter.uppercase(.y), .lowercase(.y)] {
                precondition(ISLHandPoseMatcher.assess(target, pose: sample.pose, frameSize: sample.size) == .matching, sample.item)
                for wrong in samples where wrong.label != "Y" {
                    precondition(ISLHandPoseMatcher.assess(target, pose: wrong.pose, frameSize: wrong.size) != .matching, wrong.item)
                }
                // Small joint jitter, image mirroring and hand ordering preserve the web relation.
                for offset in [CGFloat(-0.001), 0.001] {
                    let hands = sample.pose.hands.reversed().map { hand in
                        let joints = hand.landmarks.mapValues { point in
                            HandLandmark(name: point.name, point: CGPoint(x: 1 - point.point.x + offset, y: point.point.y + offset), confidence: point.confidence)
                        }
                        return DetectedHand(id: hand.id, chirality: .unknown, landmarks: joints, wristLocation: nil, confidence: 1)
                    }
                    precondition(ISLHandPoseMatcher.assess(target, pose: MultiHandPose(hands: hands), frameSize: sample.size) == .matching)
                }
                let hiddenHands = sample.pose.hands.map { hand in
                    var joints = hand.landmarks; joints.removeValue(forKey: "index_tip")
                    return DetectedHand(id: hand.id, chirality: .unknown, landmarks: joints, wristLocation: hand.wristLocation, confidence: 1)
                }
                let hidden = MultiHandPose(hands: hiddenHands)
                var evaluation = ISLPracticeEvaluation(character: target, attemptID: UUID())
                for frame in 0..<10 {
                    let result = evaluation.evaluate(pose: sample.pose, frameSize: sample.size, at: Double(frame) / 20)
                    if let confirmation = result.confirmation { precondition(progress.record(confirmation)) }
                }
                let result = evaluation.evaluate(pose: hidden, frameSize: sample.size, at: 0.55)
                precondition(result.confirmation == nil)
                for frame in 12..<18 {
                    let lost = evaluation.evaluate(pose: hidden, frameSize: sample.size, at: Double(frame) / 20)
                    precondition(lost.confirmation == nil && lost.feedback != .correct)
                }
            }
        }
        precondition(PracticeProgressStore(defaults: defaults).record(for: .uppercase(.y))?.count == 2)
        precondition(PracticeProgressStore(defaults: defaults).record(for: .lowercase(.y))?.count == 2)
        for letter in [ISLLetter.s, .w] {
            precondition(!ISLHandPoseMatcher.supports(.uppercase(letter)))
            precondition(!ISLHandPoseMatcher.supports(.lowercase(letter)))
            precondition(!progress.record(ISLPracticeConfirmation(character: .uppercase(letter), attemptID: UUID())))
        }
        print("Passed Y photograph geometry, competing signs, jitter, mirroring, occlusion, hold, and separate persisted case records. S/W cannot award progress.")
    }

    private static func checkCheekSequence() {
        let size = CGSize(width: 1280, height: 720)
        let face = ISLFaceGeometry(bounds: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.45),
                                   nose: CGPoint(x: 0.5, y: 0.55), mouth: CGPoint(x: 0.5, y: 0.4),
                                   leftEye: CGPoint(x: 0.43, y: 0.65), rightEye: CGPoint(x: 0.57, y: 0.65))
        func pose(offset: CGFloat = 0, raised: Int = 1) -> MultiHandPose {
            MultiHandPose(hands: [HandFixture(raised: raised).hand(indexBase: CGPoint(x: 461.8 + offset, y: 296), angle: -.pi / 3, frame: size)])
        }
        let still = pose()
        precondition(ISLContextPoseMatcher.assess(.i, pose: still, size: size, face: face) == .matching)
        for target in [PracticeCharacter.uppercase(.i), .lowercase(.i)] {
            var evaluation = ISLPracticeEvaluation(character: target, attemptID: UUID())
            for frame in 0..<12 {
                let result = evaluation.evaluate(pose: still, frameSize: size, at: Double(frame) / 20, face: face)
                precondition(result.confirmation == nil && result.feedback != .correct, "A stationary hand cannot supply an approach.")
            }
            evaluation = ISLPracticeEvaluation(character: target, attemptID: UUID())
            for frame in 0..<5 {
                _ = evaluation.evaluate(pose: pose(offset: CGFloat(frame - 4) * 20), frameSize: size, at: Double(frame) / 20, face: face)
            }
            var confirmations: [ISLPracticeConfirmation] = []
            for frame in 5..<18 {
                let result = evaluation.evaluate(pose: still, frameSize: size, at: Double(frame) / 20, face: face)
                if let confirmation = result.confirmation { confirmations.append(confirmation) }
            }
            precondition(confirmations.count == 1 && confirmations[0].character == target, "Observed approach then hold confirms only the current case.")
            for frame in 18..<25 {
                let result = evaluation.evaluate(pose: still, frameSize: size, at: Double(frame) / 20, face: nil)
                precondition(result.confirmation == nil && (frame < 20 || result.feedback != .correct))
            }
            for wrong in [pose(offset: 200), pose(raised: 2)] {
                precondition(ISLContextPoseMatcher.assess(.i, pose: wrong, size: size, face: face) != .matching)
            }
        }
        print("Passed constructed I approach/hold, stationary-hand rejection, missing face, wrong location, competing V, and case routing. These are unit tests, not physical gesture validation.")
    }
}
