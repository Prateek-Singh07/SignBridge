import CoreGraphics
import Foundation

/// Run with the standalone Swift command in the README.
@main
enum ISLMatchingChecks {
    static func main() throws {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--check-restored" {
            let defaults = UserDefaults(suiteName: CommandLine.arguments[2])!
            let restored = PracticeProgressStore(defaults: defaults)
            expect(restored.total == 12, "confirmed practices restored in a fresh process (got \(restored.total))")
            expect(restored.record(for: .lowercase(.l))?.count == 2, "separate lowercase progress restored")
            expect(restored.record(for: .uppercase(.l))?.count == 1, "uppercase progress restored")
            expect(restored.record(for: .number(.five))?.count == 1, "number progress restored")
            return
        }
        let size = CGSize(width: 1280, height: 720)
        let portrait = CGSize(width: 720, height: 1280)
        let l = HandFixture(raised: 1, thumbOut: true)
        let one = HandFixture(raised: 1)
        let two = HandFixture(raised: 2)
        let five = HandFixture(raised: 4, thumbOut: true)
        let center = CGPoint(x: 500, y: 300)
        let t = MultiHandPose(hands: [
            one.hand(indexBase: CGPoint(x: 400, y: 220), frame: size),
            one.hand(id: 2, indexBase: CGPoint(x: 452, y: 313), angle: .pi / 2, frame: size)
        ])
        let x = MultiHandPose(hands: [
            one.hand(indexBase: CGPoint(x: 350, y: 245), angle: -.pi / 3, frame: size),
            one.hand(id: 2, indexBase: CGPoint(x: 450, y: 245), angle: .pi / 3, frame: size)
        ])
        let single = { (hand: HandFixture) in
            MultiHandPose(hands: [hand.hand(indexBase: center, frame: size)])
        }

        let positives: [(PracticeCharacter, MultiHandPose)] = [
            (.uppercase(.l), single(l)),
            (.uppercase(.t), t),
            (.uppercase(.v), single(two)),
            (.uppercase(.x), x),
            (.lowercase(.l), single(l)),
            (.lowercase(.t), t),
            (.lowercase(.v), single(two)),
            (.lowercase(.x), x),
            (.number(.one), single(one)),
            (.number(.two), single(two)),
            (.number(.five), single(five))
        ]
        let reportOnly = CommandLine.arguments.contains("--tolerance-report")
        checkTolerance(positives, size: size, reportOnly: reportOnly)
        if reportOnly { return }

        checkBeginnerSensitivity(positives, frameSize: size)
        try checkPhotoLandmarks()
        try checkRepairLandmarks()
        try checkFinalLetterPairs()
        let oneHand = single(l)
        checkProjectedCurl(oneHand.hands[0], frameSize: size)
        let missingIntermediate = MultiHandPose(hands: [withLowConfidence(oneHand.hands[0], joint: "index_dip")])
        let missingTip = MultiHandPose(hands: [withLowConfidence(oneHand.hands[0], joint: "index_tip")])
        var balancedHold = ISLPracticeEvaluation(character: .lowercase(.l), attemptID: UUID())
        var strictHold = ISLPracticeEvaluation(character: .lowercase(.l), attemptID: UUID(), sensitivity: .strict)
        for frame in 0...9 {
            // Interrupt the hold once before guidance appears and once after it appears.
            let pose = frame == 1 || frame == 6 ? missingTip : oneHand
            let result = balancedHold.evaluate(pose: pose, frameSize: size, at: Double(frame) / 20)
            let strict = strictHold.evaluate(pose: pose, frameSize: size, at: Double(frame) / 20)
            expect((frame == 9) == (result.confirmation != nil), "eight accepted frames still required despite two dropouts")
            expect(strict.confirmation == nil, "Strict requires uninterrupted matching")
        }
        var unreadableHold = ISLPracticeEvaluation(character: .lowercase(.l), attemptID: UUID())
        for frame in 0..<16 {
            let pose = frame % 6 < 4 ? oneHand : missingTip
            let result = unreadableHold.evaluate(pose: pose, frameSize: size, at: Double(frame) / 20)
            expect(result.confirmation == nil, "consecutive losses of a defining joint reset the hold")
        }
        var changedHandHold = ISLPracticeEvaluation(character: .lowercase(.l), attemptID: UUID())
        let otherHand = l.hand(id: 2, indexBase: center, frame: size)
        for frame in 0...13 {
            let pose = frame == 5 ? MultiHandPose(hands: [withLowConfidence(otherHand, joint: "index_tip")]) : oneHand
            let result = changedHandHold.evaluate(pose: pose, frameSize: size, at: Double(frame) / 20)
            expect((frame == 13) == (result.confirmation != nil), "uncertainty on a different tracked hand resets the hold")
        }
        expect(ISLHandPoseMatcher.assess(.lowercase(.l), pose: missingIntermediate, frameSize: size,
                                         sensitivity: .beginnerFriendly) == .matching,
               "one weak interior joint can be omitted with the essential joints still visible")

        let closeT = MultiHandPose(hands: [t.hands[0], transform(t.hands[1], in: size, offset: CGPoint(x: 0, y: 22))])
        let contactHint = "Bring the upright fingertip to the underside of the horizontal finger."
        expect(ISLHandPoseMatcher.assess(.lowercase(.t), pose: closeT, frameSize: size) == .close(contactHint),
               "a small but unacceptable T gap receives a specific correction")
        var contactHold = ISLPracticeEvaluation(character: .lowercase(.t), attemptID: UUID())
        for frame in 0...8 {
            let result = contactHold.evaluate(pose: frame == 6 ? closeT : t, frameSize: size, at: Double(frame) / 20)
            expect((frame == 8) == (result.confirmation != nil), "one borderline frame does not erase a nearly completed hold")
        }
        var borderline = ISLPracticeEvaluation(character: .lowercase(.t), attemptID: UUID())
        for frame in 0..<12 {
            let result = borderline.evaluate(pose: closeT, frameSize: size, at: Double(frame) / 20)
            expect(result.confirmation == nil, "a close pose never confirms")
            if frame == 11 { expect(result.feedback == .incorrect(contactHint), "close pose gives live guidance") }
        }
        for frame in 12..<20 {
            let result = borderline.evaluate(pose: t, frameSize: size, at: Double(frame) / 20)
            expect((frame == 19) == (result.confirmation != nil), "close frames do not count toward confirmation")
        }
        let grace = borderline.evaluate(pose: closeT, frameSize: size, at: 1)
        expect(grace.feedback == .correct && grace.confirmation == nil, "one close frame does not flicker")
        let recovered = borderline.evaluate(pose: t, frameSize: size, at: 1.05)
        expect(recovered.feedback == .correct && recovered.confirmation == nil, "recover without a duplicate match")
        _ = borderline.evaluate(pose: closeT, frameSize: size, at: 1.10)
        let sustainedDeviation = borderline.evaluate(pose: closeT, frameSize: size, at: 1.15)
        expect(sustainedDeviation.feedback == .incorrect(contactHint), "two close frames replace success with guidance")

        // Small landmark jitter permits an ordinary hold, while the large-motion test below still rejects it.
        var jitteredHold = ISLPracticeEvaluation(character: .lowercase(.l), attemptID: UUID())
        for frame in 0..<10 {
            let hand = l.hand(indexBase: center, frame: size)
            let jitter = CGPoint(x: frame.isMultiple(of: 2) ? 3 : -3, y: CGFloat(frame % 3))
            let pose = MultiHandPose(hands: [transform(hand, in: size, offset: jitter)])
            let result = jitteredHold.evaluate(pose: pose, frameSize: size, at: Double(frame) / 20)
            expect((frame == 7) == (result.confirmation != nil), "small jitter confirms only after the normal hold")
        }

        for (target, pose) in positives {
            expect(ISLHandPoseMatcher.assess(target, pose: pose, frameSize: size) == .matching, "accept \(target.name)")
            expect(ISLHandPoseMatcher.assess(target, pose: mirrored(pose), frameSize: size) == .matching, "accept mirrored \(target.name)")
        }
        for (target, pose) in [
            (PracticeCharacter.uppercase(.l), single(one)),
            (.uppercase(.x), t),
            (.uppercase(.t), x),
            (.uppercase(.t), single(one)),
            (.uppercase(.v), single(five)),
            (.number(.one), single(l)),
            (.number(.two), single(HandFixture(raised: 2, thumbOut: true))),
            (.number(.five), single(two))
        ] {
            let result = ISLHandPoseMatcher.assess(target, pose: pose, frameSize: size)
            if case .incorrect = result {} else { fatalError("reject \(target.name): \(result)") }
        }
        expect(ISLHandPoseMatcher.assess(.lowercase(.l), pose: single(one), frameSize: size)
               == .incorrect("Extend your thumb out to the side."),
               "lowercase l identifies a tucked thumb")
        let gappedT = MultiHandPose(hands: [
            t.hands[0], one.hand(id: 2, indexBase: CGPoint(x: 452, y: 342), angle: .pi / 2, frame: size)
        ])
        if case .incorrect = ISLHandPoseMatcher.assess(.uppercase(.t), pose: gappedT, frameSize: size) {} else {
            fatalError("T with separated index fingers must fail")
        }
        let portraitL = MultiHandPose(hands: [l.hand(indexBase: center, frame: portrait)])
        expect(ISLHandPoseMatcher.assess(.uppercase(.l), pose: portraitL, frameSize: portrait) == .matching,
               "accept the same geometry in portrait")
        if case .uncertain = ISLHandPoseMatcher.assess(.uppercase(.i), pose: single(one), frameSize: size) {} else {
            fatalError("I requires measured face-relative information")
        }
        expect(ISLHandPoseMatcher.assess(.number(.five), pose: .empty, frameSize: size) == .noHand, "no hands")

        let pose = single(l)
        let original = pose.hands[0]
        let unreadable = DetectedHand(id: original.id, chirality: original.chirality,
            landmarks: original.landmarks.filter { $0.key != "index_tip" }, wristLocation: original.wristLocation, confidence: 1)
        if case .uncertain = ISLHandPoseMatcher.assess(.uppercase(.l), pose: MultiHandPose(hands: [unreadable]), frameSize: size) {} else {
            fatalError("a missing fingertip should make the result uncertain")
        }

        var stabilizer = ISLFeedbackStabilizer()
        expect(stabilizer.update(.matching, pose: pose, frameSize: size, at: 0) == .evaluating, "first match evaluates")
        for frame in 1...6 {
            expect(stabilizer.update(.matching, pose: pose, frameSize: size, at: Double(frame) / 20) == .holdSteady,
                   "early matching frames request a steady hold")
        }
        expect(stabilizer.update(.matching, pose: pose, frameSize: size, at: 0.35) == .correct, "steady match is confirmed")
        var mixedFrames = stabilizer
        _ = mixedFrames.update(.incorrect("First adjustment"), pose: pose, frameSize: size, at: 0.40)
        _ = mixedFrames.update(.uncertain("Occluded fingertip"), pose: pose, frameSize: size, at: 0.45)
        expect(mixedFrames.update(.incorrect("Other adjustment"), pose: pose, frameSize: size, at: 0.50) != .correct,
               "different uncertain or incorrect frames cannot keep success on screen")
        let wrong = ISLHandPoseMatcher.Assessment.incorrect("Extend your thumb.")
        for frame in 8...11 {
            _ = stabilizer.update(wrong, pose: single(one), frameSize: size, at: Double(frame) / 20)
        }
        expect(stabilizer.feedback == .incorrect("Extend your thumb."), "sustained mismatch shows a corrective hint")
        for frame in 12...14 {
            _ = stabilizer.update(.uncertain("Show your fingertip."), pose: pose, frameSize: size, at: Double(frame) / 18)
        }
        expect(stabilizer.feedback == .cannotVerify("Show your fingertip."), "sustained uncertainty has its own state")

        stabilizer = ISLFeedbackStabilizer()
        for frame in 0..<20 {
            let offset = frame.isMultiple(of: 2) ? 0.0 : 30.0
            let moving = MultiHandPose(hands: [l.hand(indexBase: CGPoint(x: center.x + offset, y: center.y), frame: size)])
            let feedback = stabilizer.update(.matching, pose: moving, frameSize: size, at: Double(frame) / 20)
            expect(feedback != .correct, "motion prevents a match")
        }
        stabilizer = ISLFeedbackStabilizer()
        for frame in 0..<20 {
            let feedback = stabilizer.update(.matching, pose: pose, frameSize: size, at: Double(frame) / 100)
            expect(feedback != .correct, "fast frames alone cannot confirm a match")
        }
        _ = stabilizer.update(.matching, pose: pose, frameSize: size, at: 2)
        expect(stabilizer.feedback != .correct, "a frame gap breaks a match streak")
        _ = stabilizer.update(.noHand, pose: .empty, frameSize: size, at: 2.1)
        expect(stabilizer.update(.noHand, pose: .empty, frameSize: size, at: 2.2) == .noHand, "hands removed")
        let suite = "SignBridge.PracticeTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = PracticeProgressStore(defaults: defaults)
        expect(progress.total == 0, "new practice store is empty")

        let supported = PracticeCategory.allCases.flatMap(\.characters).filter(ISLHandPoseMatcher.supports)
        let newLetters: [ISLLetter] = [.a, .b, .c, .d, .e, .f, .g, .i, .j, .k, .m, .n, .o, .p, .q, .r, .u, .y, .z]
        let addedCases = newLetters.flatMap { [PracticeCharacter.uppercase($0), .lowercase($0)] }
        let addedNumerals: [ISLNumber] = [.three, .four, .six, .seven, .eight, .nine]
        expect(Set(supported) == Set(positives.map(\.0) + addedCases + addedNumerals.map(PracticeCharacter.number)),
               "recognition coverage matches the tested items")
        expect(Set(PracticeCategory.allCases.flatMap(\.characters).map(\.practiceProgressKey)).count == 61,
               "practice progress keys are distinct")
        for category in PracticeCategory.allCases {
            let entries = category.characters
            for (index, character) in entries.enumerated() {
                let previous = index == 0 ? nil : entries[index - 1]
                let next = index + 1 == entries.count ? nil : entries[index + 1]
                expect(character.neighbor(at: -1) == previous && character.neighbor(at: 1) == next,
                       "the practice stepper stays in the selected category")
            }
        }

        for (target, correctPose) in positives {
            var evaluation = ISLPracticeEvaluation(character: target, attemptID: UUID())
            let empty = evaluation.evaluate(pose: .empty, frameSize: size, at: 0)
            expect(empty.feedback == .noHand && empty.confirmation == nil, "no hand cannot confirm \(target.name)")

            let incorrectPose = target == .number(.five) ? single(one) : single(five)
            _ = evaluation.evaluate(pose: incorrectPose, frameSize: size, at: 0.05)
            let wrongPoseResult = evaluation.evaluate(pose: incorrectPose, frameSize: size, at: 0.1)
            if case .incorrect = wrongPoseResult.feedback {} else { fatalError("missing live correction for \(target.name)") }
            expect(wrongPoseResult.confirmation == nil, "wrong poses cannot save progress")

            var confirmations: [ISLPracticeConfirmation] = []
            for frame in 3...11 {
                let result = evaluation.evaluate(pose: correctPose, frameSize: size, at: Double(frame) / 20)
                if frame == 4 { expect(result.feedback == .holdSteady, "correct pose should first require a hold") }
                if let confirmed = result.confirmation { confirmations.append(confirmed) }
            }
            expect(confirmations.count == 1, "stable pose emits exactly one confirmation for \(target.name)")
            expect(progress.record(confirmations[0]), "save confirmed \(target.name)")
            expect(!progress.record(confirmations[0]), "a repeated confirmation is idempotent")
            expect(progress.record(for: target)?.count == 1, "only one completed practice counted")

            _ = evaluation.evaluate(pose: incorrectPose, frameSize: size, at: 0.60)
            let changed = evaluation.evaluate(pose: incorrectPose, frameSize: size, at: 0.65)
            expect(changed.feedback != .correct && changed.confirmation == nil, "changing the pose clears success")
        }

        var selected = ISLPracticeEvaluation(character: .lowercase(.l), attemptID: UUID())
        for frame in 0...7 {
            let result = selected.evaluate(pose: pose, frameSize: size, at: Double(frame) / 20)
            if let confirmed = result.confirmation { expect(progress.record(confirmed), "save a new attempt") }
        }
        selected = ISLPracticeEvaluation(character: .lowercase(.t), attemptID: UUID())
        let afterSwitch = selected.evaluate(pose: pose, frameSize: size, at: 0.40)
        expect(afterSwitch.feedback != .correct && afterSwitch.confirmation == nil, "switching lowercase letters clears stale recognition")

        for character in PracticeCategory.allCases.flatMap(\.characters) where !ISLHandPoseMatcher.supports(character) {
            var unsupported = ISLPracticeEvaluation(character: character, attemptID: UUID())
            let result = unsupported.evaluate(pose: pose, frameSize: size, at: 0)
            expect(result.feedback == .unsupported && result.confirmation == nil, "unsupported items cannot confirm")
            expect(!progress.record(unsupported.target), "the store rejects unsupported items")
        }

        var guidance = ISLFeedbackStabilizer()
        _ = guidance.update(.incorrect("Extend your thumb."), pose: pose, frameSize: size, at: 0)
        let alternating = guidance.update(.incorrect("Raise your index finger."), pose: pose, frameSize: size, at: 0.05)
        expect(alternating == .incorrect("Raise your index finger."), "varying correction text does not block live feedback")

        _ = defaults.synchronize() // Flush the isolated test suite before starting a second process.
        let restart = Process()
        restart.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        restart.arguments = ["--check-restored", suite]
        try restart.run()
        restart.waitUntilExit()
        expect(restart.terminationStatus == 0, "progress survives a process restart")
        print("Passed mirrored and incorrect poses, lowercase switching, guidance changes, duplicate prevention, and progress across restart.")
    }

    private struct VisionSample: Decodable {
        let item: String
        let kind: String?
        let letter: String
        let width: Int
        let height: Int
        let hands: [[String: [Double]]]

        var frame: CGSize { CGSize(width: width, height: height) }
        var sign: ISLLetter { ISLLetter(rawValue: letter)! }

        var pose: MultiHandPose {
            MultiHandPose(hands: hands.enumerated().map { index, raw in
                let landmarks = Dictionary(uniqueKeysWithValues: raw.map { name, triple in
                    (name, HandLandmark(name: name, point: CGPoint(x: triple[0], y: triple[1]), confidence: Float(triple[2])))
                })
                return DetectedHand(id: index + 1, chirality: .unknown, landmarks: landmarks,
                                    wristLocation: landmarks["wrist"]?.point, confidence: 1)
            })
        }
    }

    private static func checkPhotoLandmarks() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/isl-vision-poses.json")
        let photos = try JSONDecoder().decode([VisionSample].self, from: Data(contentsOf: fixture))
        let reference = photos.filter {
            ($0.item.hasPrefix("Validation/") || $0.item == "Testing/J/215.jpg") && $0.kind == nil
        }
        expect(Set(reference.map(\.sign)) == Set([.a, .b, .c, .d, .e, .f, .g, .j, .l, .o, .p, .u, .z]),
               "each new letter and L needs a real Vision fixture")
        let suite = "signbridge-alphabet-checks-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = PracticeProgressStore(defaults: defaults)
        for sample in reference {
            for target in [PracticeCharacter.uppercase(sample.sign), .lowercase(sample.sign)] {
                let scaled = transform(sample.pose, in: sample.frame, scale: 0.96, angle: .pi / 120)
                expect(ISLHandPoseMatcher.assess(target, pose: sample.pose, frameSize: sample.frame) == .matching, sample.item)
                expect(ISLHandPoseMatcher.assess(target, pose: mirrored(sample.pose), frameSize: sample.frame) == .matching,
                       "mirrored \(sample.item)")
                expect(ISLHandPoseMatcher.assess(target, pose: scaled, frameSize: sample.frame) == .matching,
                       "slightly tilted and resized \(sample.item)")
                for incorrect in photos where incorrect.letter != sample.letter {
                    expect(ISLHandPoseMatcher.assess(target, pose: incorrect.pose, frameSize: incorrect.frame) != .matching,
                           "should reject \(incorrect.item) for \(target.name)")
                }

                var evaluation = ISLPracticeEvaluation(character: target, attemptID: UUID())
                let wrong = photos.first { $0.sign == .v }!
                for index in 0..<3 {
                    let result = evaluation.evaluate(pose: wrong.pose, frameSize: wrong.frame, at: Double(index) / 20)
                    expect(result.confirmation == nil && result.feedback != .correct, "wrong photo cannot confirm")
                }
                for index in 3...10 {
                    let result = evaluation.evaluate(pose: scaled, frameSize: sample.frame, at: Double(index) / 20)
                    if index == 4 { expect(result.feedback == .holdSteady, "new pose shows hold guidance") }
                    expect((index == 10) == (result.confirmation != nil), "eight accepted frames needed for \(target.name)")
                    if let event = result.confirmation {
                        expect(event.character == target && progress.record(event), "save \(target.name) with its own key")
                        expect(!progress.record(event), "replayed confirmation cannot add another result")
                    }
                }
                expect(progress.record(for: target)?.count == 1, "separate progress for \(target.name)")
            }
        }
        for (letter, competitor) in [(ISLLetter.t, "e/E154.jpg"), (.x, "Testing/J/215.jpg")] {
            let sample = photos.first { $0.item == competitor }!
            let assessment = ISLHandPoseMatcher.assess(.lowercase(letter), pose: sample.pose, frameSize: sample.frame)
            expect(assessment != .matching, "\(competitor) must not confirm \(letter.name)")
        }
        expect(PracticeProgressStore(defaults: defaults).total == 26, "restore real-landmark completions for both cases")
        for sample in photos where sample.kind == "recovery" {
            for target in [PracticeCharacter.uppercase(sample.sign), .lowercase(sample.sign)] {
                var evaluation = ISLPracticeEvaluation(character: target, attemptID: UUID())
                for frame in 0...7 {
                    let result = evaluation.evaluate(pose: sample.pose, frameSize: sample.frame, at: Double(frame) / 20)
                    expect((result.confirmation != nil) == (frame == 7), "confirm \(sample.item) with occluded palm")
                }
            }
        }
        print("Passed Vision photo landmarks for 13 letters in both written cases with matching, rejection, and progress checks.")
    }

    private static func checkRepairLandmarks() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
        let decoder = JSONDecoder()
        let photos = try decoder.decode([VisionSample].self, from: Data(contentsOf: directory.appendingPathComponent("isl-practice-repair-poses.json")))
        let alphabet = try decoder.decode([VisionSample].self, from: Data(contentsOf: directory.appendingPathComponent("isl-vision-poses.json")))
        let wrong = alphabet.first { $0.sign == .v }!
        let suite = "SignBridge.PracticeRepairs.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = PracticeProgressStore(defaults: defaults)
        var count = 0
        for photo in photos {
            let targets: [PracticeCharacter]
            if let value = Int(photo.letter), let number = ISLNumber(rawValue: value) {
                if [1, 2, 5].contains(value) { continue }
                targets = [.number(number)]
            } else {
                targets = [.uppercase(photo.sign), .lowercase(photo.sign)]
            }
            for target in targets {
                let slightlyTilted = transform(photo.pose, in: photo.frame, scale: 0.96, angle: .pi / 150)
                for pose in [photo.pose, mirrored(photo.pose), slightlyTilted] {
                    expect(ISLHandPoseMatcher.assess(target, pose: pose, frameSize: photo.frame) == .matching,
                           "match \(target.name) from \(photo.item)")
                }
                let competitors = target.alphabetLetter == nil ? photos : photos + alphabet
                for other in competitors where other.letter != photo.letter {
                    expect(ISLHandPoseMatcher.assess(target, pose: other.pose, frameSize: other.frame) != .matching,
                           "\(target.name) must reject \(other.item)")
                }
                var evaluation = ISLPracticeEvaluation(character: target, attemptID: UUID())
                for frame in 0..<3 {
                    let result = evaluation.evaluate(pose: wrong.pose, frameSize: wrong.frame, at: Double(frame) / 20)
                    expect(result.confirmation == nil, "incorrect pose must not confirm \(target.name)")
                }
                for frame in 3...10 {
                    let result = evaluation.evaluate(pose: slightlyTilted, frameSize: photo.frame, at: Double(frame) / 20)
                    expect(result.acceptedFrames == frame - 2, "show hold progress for \(target.name)")
                    expect((result.confirmation != nil) == (frame == 10), "require the full hold for \(target.name)")
                    if let event = result.confirmation {
                        expect(event.character == target && progress.record(event), "save \(target.name)")
                        expect(!progress.record(event), "ignore duplicate \(target.name)")
                    }
                }
                expect(PracticeProgressStore(defaults: defaults).record(for: target)?.count == 1,
                       "reload \(target.practiceProgressKey)")
                count += 1
            }
        }
        expect(count == 18 && progress.total == count, "all repaired practice IDs were verified")
        print("Passed 18 repaired practice IDs with photo landmarks, competitors, hold progress, and persisted completion.")
    }

    private static func checkProjectedCurl(_ hand: DetectedHand, frameSize: CGSize) {
        let base = hand.landmarks["middle_mcp"]!.point
        let projected = remap(hand) { landmark in
            let offset: CGPoint
            switch landmark.name {
            case "middle_pip": offset = CGPoint(x: 6, y: 55)
            case "middle_dip": offset = CGPoint(x: 15, y: 53)
            case "middle_tip": offset = CGPoint(x: 10, y: 44)
            default: return landmark.point
            }
            return CGPoint(x: base.x + offset.x / frameSize.width, y: base.y + offset.y / frameSize.height)
        }
        let pose = MultiHandPose(hands: [projected])
        let target = PracticeCharacter.lowercase(.l)
        expect(ISLHandPoseMatcher.assess(target, pose: pose, frameSize: frameSize, sensitivity: .beginnerFriendly) != .matching,
               "the additional fingertip-projection gate can reject a visibly curled finger")
        expect(ISLHandPoseMatcher.assess(target, pose: pose, frameSize: frameSize, sensitivity: .balanced) == .matching,
               "the previous curl geometry accepts the same handshape")
        var practice = ISLPracticeEvaluation(character: target, attemptID: UUID())
        for frame in 0...7 {
            let result = practice.evaluate(pose: pose, frameSize: frameSize, at: Double(frame) / 20)
            expect((frame == 7) == (result.confirmation != nil), "live practice uses the restored Balanced geometry")
        }
        print("Projected curl regression: would reject in Beginner-Friendly, confirms in default practice.")
    }

    private static func checkTolerance(
        _ positives: [(PracticeCharacter, MultiHandPose)], size: CGSize, reportOnly: Bool
    ) {
        var accepted = 0
        var positiveCount = 0
        var falseMatches = 0
        var negativeCount = 0

        func geometry(_ item: PracticeCharacter) -> String {
            if item.alphabetLetter == .v || item == .number(.two) { return "V/2" }
            return item.alphabetLetter?.name ?? item.name
        }

        for (target, pose) in positives {
            let raised = geometry(target) == "V/2" ? 2 : (target == .number(.five) ? 4 : 1)
            let adjustedSpacing: MultiHandPose
            if geometry(target) == "T" || geometry(target) == "X" {
                let offset = geometry(target) == "T" ? CGPoint(x: 0, y: 16) : CGPoint(x: 50, y: 0)
                adjustedSpacing = MultiHandPose(hands: [pose.hands[0], transform(pose.hands[1], in: size, offset: offset)])
            } else {
                adjustedSpacing = adjustSpacing(pose, target: target, in: size)
            }

            let versions = [
                ("reference", pose),
                ("relaxed bend", bendRaisedFingers(pose, count: raised, in: size)),
                ("wrist tilt", transform(pose, in: size, angle: .pi / 15)),
                ("spacing", adjustedSpacing),
                ("small hands", transform(pose, in: size, scale: 0.76)),
                ("large hands", transform(pose, in: size, scale: 1.25)),
                ("farther and shifted", transform(pose, in: size, scale: 0.60, offset: CGPoint(x: -45, y: 38))),
                ("closer and shifted", transform(pose, in: size, scale: 1.34, offset: CGPoint(x: 42, y: 20)))
            ]
            for (version, example) in versions {
                let result = ISLHandPoseMatcher.assess(target, pose: example, frameSize: size)
                positiveCount += 1
                if result == .matching { accepted += 1 }
                if !reportOnly {
                    expect(result == .matching, "\(target.accessibilityName) with \(version): \(result)")
                }

                for (other, _) in positives where geometry(other) != geometry(target) {
                    let mismatch = ISLHandPoseMatcher.assess(other, pose: example, frameSize: size)
                    negativeCount += 1
                    if mismatch == .matching {
                        falseMatches += 1
                        if reportOnly { print("\(target.accessibilityName) with \(version) → \(other.accessibilityName)") }
                    }
                    if !reportOnly {
                        expect(mismatch != .matching, "\(target.accessibilityName) with \(version) mistaken for \(other.accessibilityName)")
                    }
                }
            }
        }
        print("Tolerance matrix: \(accepted)/\(positiveCount) accepted, \(falseMatches)/\(negativeCount) competing cases accepted.")
    }

    private static func checkBeginnerSensitivity(
        _ positives: [(PracticeCharacter, MultiHandPose)], frameSize: CGSize
    ) {
        var newCases = 0
        var oldCases = 0
        var competitors = 0
        for (character, pose) in positives {
            let variants: [MultiHandPose] = [
                bendRaisedFingers(pose, count: 1, in: frameSize, amount: 1.45),
                transform(pose, in: frameSize, angle: 0.30),
                MultiHandPose(hands: pose.hands.map { withLowConfidence($0, joint: "index_dip") })
            ]
            for (index, example) in variants.enumerated() {
                let beginner = ISLHandPoseMatcher.assess(character, pose: example, frameSize: frameSize, sensitivity: .beginnerFriendly)
                let balanced = ISLHandPoseMatcher.assess(character, pose: example, frameSize: frameSize, sensitivity: .balanced)
                if beginner == .matching { newCases += 1 }
                if balanced == .matching { oldCases += 1 }
                expect(beginner == .matching, "beginner accepts \(character.accessibilityName) variation \(index): \(beginner)")
                for (other, _) in positives {
                    let sameLetter = character.alphabetLetter != nil && character.alphabetLetter == other.alphabetLetter
                    let sameVShape = (character.alphabetLetter == .v || character == .number(.two))
                        && (other.alphabetLetter == .v || other == .number(.two))
                    guard character != other, !sameLetter, !sameVShape else { continue }
                    competitors += 1
                    expect(ISLHandPoseMatcher.assess(other, pose: example, frameSize: frameSize, sensitivity: .beginnerFriendly) != .matching,
                           "\(character.accessibilityName) mistaken for \(other.accessibilityName)")
                }
            }
            let essentialMissing = MultiHandPose(hands: pose.hands.map { withLowConfidence($0, joint: "index_tip") })
            for mode in [ISLRecognitionSensitivity.strict, .balanced, .beginnerFriendly] {
                expect(ISLHandPoseMatcher.assess(character, pose: essentialMissing, frameSize: frameSize, sensitivity: mode) != .matching,
                       "missing index tip blocks confirmation for \(character.accessibilityName)")
            }
        }

        let x = positives.first { $0.0 == .lowercase(.x) }!.1
        let rotatedX = transform(x, in: frameSize, angle: 0.30)
        expect(ISLHandPoseMatcher.assess(.lowercase(.x), pose: rotatedX, frameSize: frameSize, sensitivity: .strict) != .matching,
               "strict mode applies tighter geometric requirements")
        expect(oldCases < newCases, "Beginner-Friendly expands acceptance over Balanced on this challenge set")
        print("Beginner challenge set: Balanced \(oldCases)/33, Beginner-Friendly \(newCases)/33, 0/\(competitors) competing cases accepted.")
    }

    private static func withLowConfidence(_ hand: DetectedHand, joint: String) -> DetectedHand {
        var landmarks = hand.landmarks
        if let point = landmarks[joint]?.point {
            landmarks[joint] = HandLandmark(name: joint, point: point, confidence: 0.42)
        }
        return DetectedHand(id: hand.id, chirality: hand.chirality, landmarks: landmarks,
                            wristLocation: hand.wristLocation, confidence: hand.confidence)
    }

    private static func transform(
        _ pose: MultiHandPose, in size: CGSize, scale: CGFloat = 1,
        angle: CGFloat = 0, offset: CGPoint = .zero
    ) -> MultiHandPose {
        MultiHandPose(hands: pose.hands.map { transform($0, in: size, scale: scale, angle: angle, offset: offset) })
    }

    private static func transform(
        _ hand: DetectedHand, in size: CGSize, scale: CGFloat = 1,
        angle: CGFloat = 0, offset: CGPoint = .zero
    ) -> DetectedHand {
        let center = CGPoint(x: 0.36, y: 0.47)
        return remap(hand) { landmark in
            let x = (landmark.point.x - center.x) * size.width
            let y = (landmark.point.y - center.y) * size.height
            return CGPoint(x: center.x + (scale * (x * cos(angle) - y * sin(angle)) + offset.x) / size.width,
                           y: center.y + (scale * (x * sin(angle) + y * cos(angle)) + offset.y) / size.height)
        }
    }

    private static func bendRaisedFingers(
        _ pose: MultiHandPose, count: Int, in size: CGSize, amount: CGFloat = 1
    ) -> MultiHandPose {
        let names = ["index", "middle", "ring", "little"].prefix(count)
        return MultiHandPose(hands: pose.hands.map { hand in
            remap(hand) { landmark in
                for name in names {
                    guard landmark.name == "\(name)_pip" || landmark.name == "\(name)_dip",
                          let base = hand.landmarks["\(name)_mcp"]?.point,
                          let tip = hand.landmarks["\(name)_tip"]?.point else { continue }
                    let bow = (landmark.name.hasSuffix("_pip") ? 0.23 : 0.15) * amount
                    return CGPoint(x: landmark.point.x + (tip.y - base.y) * size.height / size.width * bow,
                                   y: landmark.point.y - (tip.x - base.x) * size.width / size.height * bow)
                }
                return landmark.point
            }
        })
    }

    private static func adjustSpacing(_ pose: MultiHandPose, target: PracticeCharacter, in size: CGSize) -> MultiHandPose {
        MultiHandPose(hands: pose.hands.map { hand in
            remap(hand) { landmark in
                let name = landmark.name
                let point = landmark.point
                if target.alphabetLetter == .v || target == .number(.two) {
                    for finger in ["index", "middle"] {
                        if name.hasPrefix(finger + "_"), let base = hand.landmarks[finger + "_mcp"]?.point {
                            return CGPoint(x: base.x + (point.x - base.x) * 0.68, y: point.y)
                        }
                    }
                } else if target == .number(.five), name.hasPrefix("little_"),
                          let base = hand.landmarks["little_mcp"]?.point {
                    return CGPoint(x: base.x + (point.x - base.x) * 0.48, y: base.y + (point.y - base.y) * 0.48)
                } else if name == "thumb_tip" {
                    return CGPoint(x: point.x - 6 / size.width, y: point.y)
                }
                return point
            }
        })
    }

    private static func remap(_ hand: DetectedHand, point: (HandLandmark) -> CGPoint) -> DetectedHand {
        let landmarks = hand.landmarks.mapValues { HandLandmark(name: $0.name, point: point($0), confidence: $0.confidence) }
        return DetectedHand(id: hand.id, chirality: hand.chirality, landmarks: landmarks,
                            wristLocation: landmarks["wrist"]?.point, confidence: hand.confidence)
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ description: String) {
        precondition(condition(), description)
    }

    private static func mirrored(_ pose: MultiHandPose) -> MultiHandPose {
        MultiHandPose(hands: pose.hands.reversed().map { hand in
            let landmarks = hand.landmarks.mapValues {
                HandLandmark(name: $0.name, point: CGPoint(x: 1 - $0.point.x, y: $0.point.y), confidence: $0.confidence)
            }
            return DetectedHand(id: hand.id, chirality: .unknown, landmarks: landmarks,
                wristLocation: landmarks["wrist"]?.point, confidence: 1)
        })
    }
}

struct HandFixture {
    let raised: Int
    var thumbOut = false

    func hand(id: Int = 1, indexBase: CGPoint, angle: CGFloat = 0, frame: CGSize) -> DetectedHand {
        let scale: CGFloat = 80
        let reference = CGPoint(x: 0.4, y: 0.85)
        var points: [String: HandLandmark] = [:]

        func add(_ name: String, _ x: CGFloat, _ y: CGFloat) {
            let x = x - reference.x
            let y = y - reference.y
            let pixelX = indexBase.x + scale * (x * cos(angle) - y * sin(angle))
            let pixelY = indexBase.y + scale * (x * sin(angle) + y * cos(angle))
            points[name] = HandLandmark(name: name, point: CGPoint(x: pixelX / frame.width, y: pixelY / frame.height), confidence: 1)
        }

        add("wrist", 0, 0)
        let bases = [reference, CGPoint(x: 0.1, y: 1), CGPoint(x: -0.2, y: 0.92), CGPoint(x: -0.45, y: 0.8)]
        for (i, name) in ["index", "middle", "ring", "little"].enumerated() {
            let base = bases[i]
            add("\(name)_mcp", base.x, base.y)
            if i < raised {
                let spread: CGFloat = raised == 1 ? 0 : 0.25 - CGFloat(i) * 0.35
                let length = 1.15 - CGFloat(i) * 0.06
                for (part, fraction): (String, CGFloat) in [("pip", 0.5), ("dip", 0.77), ("tip", 1)] {
                    add("\(name)_\(part)", base.x + fraction * spread, base.y + fraction * length)
                }
            } else {
                add("\(name)_pip", base.x + 0.04, base.y + 0.35)
                add("\(name)_dip", base.x + 0.12, base.y + 0.19)
                add("\(name)_tip", base.x + 0.03, base.y - 0.08)
            }
        }
        add("thumb_cmc", 0.28, 0.35)
        add("thumb_mp", 0.47, 0.48)
        add("thumb_ip", thumbOut ? 0.69 : 0.5, 0.58)
        add("thumb_tip", thumbOut ? 0.93 : 0.22, thumbOut ? 0.61 : 0.68)

        return DetectedHand(id: id, chirality: .unknown, landmarks: points,
            wristLocation: points["wrist"]?.point, confidence: 1)
    }
}
