import CoreGraphics
import Foundation

enum ISLRecognitionSensitivity {
    case strict
    case balanced
    case beginnerFriendly

    static let practiceDefault: Self = .balanced
}

/// Checks the projected handshape against the selected ISLRTC chart entry.
enum ISLHandPoseMatcher {
    enum Assessment: Equatable {
        case noHand, unsupported, matching
        case uncertain(String), incorrect(String), close(String)
    }

    private enum Rule: Equatable {
        case l, t, twoRaised, x, oneRaised, openHand

        var handCount: Int { self == .t || self == .x ? 2 : 1 }

        var raisedCount: Int {
            switch self {
            case .openHand: 4
            case .twoRaised: 2
            default: 1
            }
        }

        // The index must stay distinct from the folded fingers, even with a relaxed bend.
        var raisedStraightness: CGFloat {
            switch self {
            case .oneRaised, .t, .x: 0.88
            case .l, .twoRaised: 0.86
            case .openHand: 0.85
            }
        }

        func minimumReach(for finger: Int) -> CGFloat {
            if self == .openHand && finger == 3 { return 0.39 }
            return self == .oneRaised ? 0.50 : 0.47
        }

        var fingerHint: String {
            switch self {
            case .t, .x: "Extend one index finger on each hand and curl the other fingers."
            case .twoRaised: "Raise the index and middle fingers and curl the ring and little fingers."
            case .openHand: "Straighten all four fingers."
            default: "Straighten only your index finger and curl the other three fingers."
            }
        }

        init?(_ character: PracticeCharacter) {
            if let letter = character.alphabetLetter {
                switch letter {
                case .l: self = .l
                case .t: self = .t
                case .v: self = .twoRaised
                case .x: self = .x
                default: return nil
                }
            } else {
                switch character {
                case .number(.one): self = .oneRaised
                case .number(.two): self = .twoRaised
                case .number(.five): self = .openHand
                default: return nil
                }
            }
        }
    }

    static func supports(_ character: PracticeCharacter) -> Bool {
        matcher(for: character, sensitivity: .practiceDefault) != nil
    }

    private enum Matcher {
        case contextual(ISLLetter)
        case alphabet(ISLAlphabetPoseMatcher.Shape)
        case hand(Rule)
        case numeral(ISLNumber)
    }

    private static func matcher(for character: PracticeCharacter, sensitivity: ISLRecognitionSensitivity) -> Matcher? {
        if let letter = character.alphabetLetter, ISLContextPoseMatcher.supports(letter) { return .contextual(letter) }
        if let letter = character.alphabetLetter, let shape = ISLAlphabetPoseMatcher.Shape(letter),
           letter != .l || sensitivity == .balanced {
            return .alphabet(shape)
        }
        if let rule = Rule(character) { return .hand(rule) }
        guard case .number(let number) = character else { return nil }
        switch number {
        case .three, .four, .six, .seven, .eight, .nine: return .numeral(number)
        case .one, .two, .five: return nil
        }
    }

    #if DEBUG
    static func matcherName(for character: PracticeCharacter) -> String {
        switch matcher(for: character, sensitivity: .practiceDefault) {
        case .contextual(let letter): "Context geometry / \(letter.rawValue)"
        case .alphabet(let shape): "Alphabet / \(shape.rawValue)"
        case .hand(let rule): "Hand geometry / \(rule)"
        case .numeral(let number): "Numeral geometry / \(number.rawValue)"
        case nil: "Pending"
        }
    }
    #endif

    static func assess(
        _ target: PracticeCharacter, pose: MultiHandPose, frameSize: CGSize,
        sensitivity: ISLRecognitionSensitivity = .practiceDefault, reportScore: ((CGFloat) -> Void)? = nil
    ) -> Assessment {
        let rule: Rule
        switch matcher(for: target, sensitivity: sensitivity) {
        case .contextual(let letter): return ISLContextPoseMatcher.assess(letter, pose: pose, size: frameSize)
        case .alphabet(let shape):
            return ISLAlphabetPoseMatcher.assess(shape, pose: pose, frameSize: frameSize)
        case .hand(let handRule): rule = handRule
        case .numeral(let number):
            return assessNumeral(number, pose: pose, frameSize: frameSize, sensitivity: sensitivity, reportScore: reportScore)
        case nil: return .unsupported
        }
        guard !pose.isEmpty else { return .noHand }
        guard pose.handCount == rule.handCount else {
            return .incorrect(rule.handCount == 2
                ? "Bring both hands into view for this sign."
                : "Show one signing hand and lower the other.")
        }

        let hands = pose.hands.compactMap { HandGeometry($0, frameSize: frameSize, allowPartialJoints: sensitivity == .beginnerFriendly) }
        guard hands.count == rule.handCount, let first = hands.first else {
            return .uncertain("Keep the wrist and all fingertips visible and move closer if needed.")
        }

        switch rule {
        case .l, .oneRaised, .twoRaised, .openHand:
            return assessSingle(rule, hand: first, sensitivity: sensitivity, reportScore: reportScore)
        case .t, .x:
            return assessPair(rule, first, hands[1], sensitivity: sensitivity, reportScore: reportScore)
        }
    }

    private static func assessNumeral(
        _ number: ISLNumber, pose: MultiHandPose, frameSize: CGSize,
        sensitivity: ISLRecognitionSensitivity, reportScore: ((CGFloat) -> Void)?
    ) -> Assessment {
        guard let detected = pose.hands.first else { return .noHand }
        guard pose.handCount == 1 else { return .incorrect("Show one signing hand and lower the other.") }
        let visibilityHint = "Keep your wrist, thumb, and all four fingertips visible."
        guard let hand = HandGeometry(detected, frameSize: frameSize, allowPartialJoints: true),
              let index = hand.index, let thumbTip = hand.thumbTip else {
            return .uncertain(visibilityHint)
        }
        let fingers = hand.fingers.compactMap { $0 }
        guard fingers.count == 4 else {
            return .uncertain(visibilityHint)
        }
        let scale = hand.scale
        let thumbSide = hand.sidewaysDistance(to: thumbTip) / scale
        var quality = MatchQuality(sensitivity: sensitivity)
        let raised: Set<Int>
        let fingerHint: String
        switch number {
        case .three:
            raised = [0, 1, 2]
            fingerHint = "Raise your index, middle, and ring fingers. Fold your little finger."
        case .four:
            raised = [0, 1, 2, 3]
            fingerHint = "Raise all four fingers, including your little finger."
        case .six:
            raised = [3]
            fingerHint = "Raise only your little finger and curl the other three."
        case .seven:
            raised = []
            fingerHint = "Curl the middle, ring, and little fingers and leave the index free."
        case .eight:
            raised = [0, 1]
            fingerHint = "Raise your index and middle fingers and curl the other two."
        case .nine:
            raised = []
            fingerHint = "Curl the fingers inward, with the index bending around the others."
        case .one, .two, .five:
            return .unsupported  // These numerals use the existing hand rules.
        }

        for (offset, finger) in fingers.enumerated() {
            if raised.contains(offset) {
                quality.require(finger.reachRatio, minimum: 0.87, margin: 0.10, hint: fingerHint)
                quality.require(hand.forwardExtension(of: finger) / scale, minimum: offset >= 2 ? 0.43 : 0.48,
                                margin: 0.12, hint: fingerHint)
            } else if offset != 0 || number != .seven {
                quality.require(-finger.reachRatio, minimum: -0.77, margin: 0.10, hint: fingerHint)
                quality.require(-hand.forwardExtension(of: finger) / scale, minimum: -0.29,
                                margin: 0.12, hint: fingerHint)
            }
        }

        switch number {
        case .three, .four, .six:
            quality.require(hand.palmAxis.dy, minimum: 0.68, margin: 0.16, hint: "Hold the palm upright.")
            quality.require(-thumbSide, minimum: -0.52, margin: 0.13,
                            hint: "Fold the thumb across the palm instead of extending it sideways.")
            if number == .four {
                let offset = CGVector(dx: index.base.x - thumbTip.x, dy: index.base.y - thumbTip.y)
                quality.require(hand.palmAxis.dot(offset) / scale, minimum: 0.03, margin: 0.12,
                                hint: "Fold the thumb below the knuckles across your palm.")
            }
        case .seven:
            guard let first = index.proximalDirection, let last = index.distalDirection else {
                return .uncertain("Keep the base and the bent tip of your index finger visible.")
            }
            let hint = "Lift the base of the index upward and bend its tip over like a hook."
            quality.require(first.dy, minimum: 0.65, margin: 0.14, hint: hint)
            quality.require(abs(last.dx), minimum: 0.76, margin: 0.14, hint: hint)
            quality.require(-first.dot(last), minimum: -0.64, margin: 0.16, hint: hint)
            quality.require(hand.forwardExtension(of: index) / scale, minimum: 0.44, margin: 0.13, hint: hint)
            quality.require(-thumbTip.distance(to: fingers[1].tip) / scale, minimum: -0.96, margin: 0.15,
                            hint: "Rest your thumb against your curled fingers.")
        case .eight:
            quality.require(hand.palmAxis.dy, minimum: 0.68, margin: 0.16, hint: "Hold the palm upright.")
            quality.require(thumbSide, minimum: 0.64, margin: 0.13, hint: "Extend the thumb sideways and leave it open.")
            let hint = "Separate your index and middle fingers."
            quality.require(index.tip.distance(to: fingers[1].tip) / scale, minimum: 0.28, margin: 0.09, hint: hint)
            quality.require(-index.direction.dot(fingers[1].direction), minimum: -0.98, margin: 0.02, hint: hint)
        case .nine:
            let sideways = "Turn the hand sideways so the curled fingers point across the screen."
            quality.require(abs(hand.palmAxis.dx), minimum: 0.80, margin: 0.12, hint: sideways)
            let thumbDown = "Angle the thumb down and keep it separate from the curled fingers."
            quality.require((hand.palmCenter.y - thumbTip.y) / scale, minimum: 0.61, margin: 0.18, hint: thumbDown)
            quality.require(thumbSide, minimum: 0.78, margin: 0.15, hint: thumbDown)
        case .one, .two, .five: break
        }
        return quality.result(reportScore)
    }

    private static func assessSingle(
        _ rule: Rule, hand: HandGeometry, sensitivity: ISLRecognitionSensitivity, reportScore: ((CGFloat) -> Void)?
    ) -> Assessment {
        let beginner = sensitivity == .beginnerFriendly
        guard hand.palmWidth >= hand.scale * (beginner ? 0.31 : 0.38) else {
            return .uncertain("Turn your hand until the camera can see the full width of your palm.")
        }

        var quality = MatchQuality(sensitivity: sensitivity)
        guard checkFingers(rule, hand: hand, quality: &quality), let index = hand.index else {
            return .uncertain("Keep every finger in view and turn the hand slightly if fingers overlap.")
        }
        // A clearly wrong finger pattern takes priority over thumb corrections.
        if quality.score < MatchQuality.closeThreshold { return quality.result(reportScore) }
        guard let thumb = hand.thumb else {
            return .uncertain("Keep your thumb and the base of your thumb visible.")
        }

        let minimumUpward: CGFloat
        switch rule {
        case .l, .openHand: minimumUpward = 0.60
        case .twoRaised: minimumUpward = 0.62
        default: minimumUpward = 0.65
        }
        let upwardHint = "Point your index finger upward."
        quality.require(index.direction.dy, minimum: minimumUpward - (beginner ? 0.07 : 0), margin: 0.12, hint: upwardHint)
        quality.prefer(index.direction.dy, minimum: minimumUpward, margin: 0.12, weight: 2, hint: upwardHint)

        let thumbSide = hand.sidewaysDistance(to: thumb.tip) / hand.scale
        if rule == .l || rule == .openHand {
            let extendedThumb = "Extend your thumb out to the side."
            let preferredThumbSide: CGFloat = rule == .l ? 0.60 : 0.54
            quality.require(thumbSide, minimum: preferredThumbSide - (beginner ? 0.06 : 0),
                            margin: 0.15, hint: extendedThumb)
            quality.prefer(thumbSide, minimum: preferredThumbSide, margin: 0.12, weight: 2, hint: extendedThumb)
            quality.prefer(thumb.reachRatio, minimum: rule == .l ? 0.79 : 0.77, margin: 0.12,
                           weight: 1, hint: extendedThumb)
            if rule == .l {
                let opposition = -abs(thumb.direction.dot(index.direction))
                let hint = "Keep the thumb sideways and the index up to form an L."
                quality.require(opposition, minimum: beginner ? -0.73 : -0.62, margin: 0.12, hint: hint)
                quality.prefer(opposition, minimum: -0.62, margin: 0.14, weight: 2, hint: hint)
            }
        } else {
            let foldedThumb = "Bring your thumb across the curled fingers."
            // Keep this cutoff separate from the minimum outward thumb for L.
            quality.require(-thumbSide, minimum: -0.51, margin: 0.11, hint: foldedThumb)
            let thumbReach = -thumb.tip.distance(to: hand.palmCenter) / hand.scale
            quality.require(thumbReach, minimum: beginner ? -0.96 : -0.86, margin: 0.13, hint: foldedThumb)
            quality.prefer(thumbReach, minimum: -0.86, margin: 0.13, weight: 2, hint: foldedThumb)
        }

        let raised = hand.fingers.prefix(rule.raisedCount)
        for (first, second) in zip(raised, raised.dropFirst()) {
            guard let first, let second else { return .uncertain("Keep the raised fingertips separate and in view.") }
            let spread = "Spread the raised fingers farther apart."
            let tipSpacing = first.tip.distance(to: second.tip) / hand.scale
            if rule == .twoRaised {
                // Tip spacing alone could accept parallel fingers on a broad palm.
                quality.require(tipSpacing, minimum: beginner ? 0.23 : 0.28, margin: 0.08, hint: spread)
                quality.require(-first.direction.dot(second.direction), minimum: beginner ? -0.99 : -0.98,
                                margin: 0.012, hint: spread)
            }
            quality.prefer(tipSpacing, minimum: rule == .twoRaised ? 0.28 : 0.14, margin: 0.08,
                           weight: 1, hint: spread)
        }
        return quality.result(reportScore)
    }

    private static func assessPair(
        _ rule: Rule, _ first: HandGeometry, _ second: HandGeometry, sensitivity: ISLRecognitionSensitivity,
        reportScore: ((CGFloat) -> Void)?
    ) -> Assessment {
        let beginner = sensitivity == .beginnerFriendly
        var quality = MatchQuality(sensitivity: sensitivity)
        let firstReadable = checkFingers(rule, hand: first, quality: &quality)
        let secondReadable = checkFingers(rule, hand: second, quality: &quality)
        guard firstReadable, secondReadable, let i = first.index, let j = second.index else {
            return .uncertain("Keep both wrists and the fingers of both hands visible.")
        }
        if quality.score < MatchQuality.closeThreshold { return quality.result(reportScore) }

        let scale = (first.scale + second.scale) / 2
        guard max(first.scale, second.scale) <= 1.8 * min(first.scale, second.scale) else {
            return .uncertain("Keep both hands at a similar distance from the camera.")
        }
        guard first.wrist.distance(to: second.wrist) <= 4.2 * scale else {
            return .incorrect("Bring your hands closer together.")
        }

        if rule == .t {
            let upright = i.direction.dy > j.direction.dy ? i : j
            let horizontal = i.direction.dy > j.direction.dy ? j : i
            let orientation = "Point one index up and hold the other horizontally above it."
            quality.require(upright.direction.dy, minimum: beginner ? 0.72 : 0.78, margin: 0.12, hint: orientation)
            quality.require(abs(horizontal.direction.dx), minimum: beginner ? 0.84 : 0.89,
                            margin: 0.10, hint: orientation)
            quality.prefer(abs(horizontal.direction.dx), minimum: 0.89, margin: 0.10, weight: 2, hint: orientation)
            quality.require(-abs(upright.direction.dot(horizontal.direction)), minimum: -0.46, margin: 0.16, hint: orientation)
            if quality.score < MatchQuality.closeThreshold { return quality.result(reportScore) }

            let contact = horizontal.project(upright.tip)
            let contactHint = "Bring the upright fingertip to the underside of the horizontal finger."
            guard (0.03...0.99).contains(contact.fraction) else { return .incorrect(contactHint) }
            quality.require(contact.fraction, minimum: 0.10, margin: 0.07, hint: contactHint)
            // A meeting near the two fingertips is the roof of E.
            quality.require(-contact.fraction, minimum: -0.83, margin: 0.05, hint: contactHint)
            quality.require(-contact.distance / scale, minimum: -0.23, margin: 0.08, hint: contactHint)
            quality.require((contact.point.y - upright.tip.y) / scale, minimum: -0.075, margin: 0.035, hint: contactHint)
        } else {
            let orientation = "Angle both index fingers upward toward each other."
            guard i.direction.dx * j.direction.dx < 0 else { return .incorrect(orientation) }
            quality.require(min(i.direction.dy, j.direction.dy), minimum: beginner ? 0.21 : 0.26,
                            margin: 0.09, hint: orientation)
            quality.require(min(abs(i.direction.dx), abs(j.direction.dx)), minimum: 0.36, margin: 0.12, hint: orientation)
            if quality.score < MatchQuality.closeThreshold { return quality.result(reportScore) }

            let (t, u) = i.intersection(with: j)
            let crossingHint = "Cross the index fingers so both fingertips extend past the crossing."
            guard (0...1).contains(t), (0...1).contains(u) else { return .incorrect(crossingHint) }
            quality.require(min(t, u), minimum: 0.24, margin: 0.08, hint: crossingHint)
            quality.require(-max(t, u), minimum: -0.95, margin: 0.04, hint: crossingHint)
            if first.showsSidewaysThumb(along: i.direction) || second.showsSidewaysThumb(along: j.direction) {
                return .incorrect("Fold both thumbs in and cross only the index fingers.")
            }
        }
        return quality.result(reportScore)
    }

    private static func checkFingers(_ rule: Rule, hand: HandGeometry, quality: inout MatchQuality) -> Bool {
        let beginner = quality.sensitivity == .beginnerFriendly
        for (offset, finger) in hand.fingers.enumerated() {
            guard let finger else { return false }
            let hint = rule.fingerHint
            let reach = finger.reach / hand.scale
            if offset < rule.raisedCount {
                quality.require(reach, minimum: rule.minimumReach(for: offset) - (beginner ? 0.05 : 0),
                                margin: 0.12, hint: hint)
                quality.require(finger.reachRatio, minimum: rule.raisedStraightness - (beginner ? 0.10 : 0),
                                margin: 0.07, hint: hint)
                quality.prefer(finger.reachRatio, minimum: rule.raisedStraightness, margin: 0.09,
                               weight: 2, hint: hint)
                if let forwardReach = finger.forwardReach {
                    quality.require(forwardReach / hand.scale, minimum: beginner ? 0.08 : 0.13,
                                    margin: 0.10, hint: hint)
                    quality.prefer(forwardReach / hand.scale, minimum: 0.13, margin: 0.12, weight: 1, hint: hint)
                }
            } else {
                quality.require(-finger.reachRatio, minimum: beginner ? -0.84 : -0.81, margin: 0.08, hint: hint)
                if beginner {
                    quality.require(-hand.forwardExtension(of: finger) / hand.scale,
                                    minimum: -0.49, margin: 0.12, hint: hint)
                }
                quality.prefer(-finger.reachRatio, minimum: -0.81, margin: 0.08, weight: 1, hint: hint)
            }
        }
        return true
    }
}

/// Essential features are gates. In beginner mode, small deviations in secondary
/// features contribute to an average and can be offset by stronger evidence.
private struct MatchQuality {
    static let closeThreshold: CGFloat = 0.65

    let sensitivity: ISLRecognitionSensitivity
    private var required: CGFloat = 1
    private var weightedTotal: CGFloat = 0
    private var totalWeight: CGFloat = 0
    private var weakestPreference: CGFloat = 1
    private var requiredHint: String?
    private var preferredHint: String?

    init(sensitivity: ISLRecognitionSensitivity) {
        self.sensitivity = sensitivity
    }

    private var threshold: CGFloat { sensitivity == .strict ? 0.86 : 0.80 }

    var score: CGFloat {
        guard required >= threshold, totalWeight > 0 else { return required }
        return 0.45 * required + 0.55 * (weightedTotal / totalWeight)
    }

    private func featureScore(_ value: CGFloat, minimum: CGFloat, margin: CGFloat) -> CGFloat {
        max(0, min(1, 0.80 + 0.15 * ((value - minimum) / margin)))
    }

    mutating func require(_ value: CGFloat, minimum: CGFloat, margin: CGFloat, hint: String) {
        let feature = featureScore(value, minimum: minimum, margin: margin)
        if feature < required {
            required = feature
            requiredHint = hint
        }
    }

    mutating func prefer(_ value: CGFloat, minimum: CGFloat, margin: CGFloat, weight: CGFloat, hint: String) {
        if sensitivity != .beginnerFriendly {
            require(value, minimum: minimum, margin: margin, hint: hint)
            return
        }
        let feature = featureScore(value, minimum: minimum, margin: margin)
        weightedTotal += feature * weight
        totalWeight += weight
        if feature < weakestPreference {
            weakestPreference = feature
            preferredHint = hint
        }
    }

    func result(_ reportScore: ((CGFloat) -> Void)?) -> ISLHandPoseMatcher.Assessment {
        reportScore?(score)
        if score >= threshold { return .matching }
        let hint = (required < threshold ? requiredHint : preferredHint) ?? "Adjust your hand to match the reference."
        return score >= Self.closeThreshold ? .close(hint) : .incorrect(hint)
    }
}

private struct HandGeometry {
    let wrist: CGPoint
    let palmCenter: CGPoint
    let palmWidth: CGFloat
    let palmAxis: CGVector
    let scale: CGFloat
    let fingers: [Finger?]
    let thumb: Finger?
    private let thumbKnuckle: CGPoint?
    let thumbTip: CGPoint?

    var index: Finger? { fingers[0] }

    init?(_ hand: DetectedHand, frameSize: CGSize, allowPartialJoints: Bool) {
        guard frameSize.width > 0, frameSize.height > 0 else { return nil }
        func point(_ key: String) -> CGPoint? {
            guard let landmark = hand.landmarks[key], landmark.confidence >= 0.50,
                  landmark.point.x.isFinite, landmark.point.y.isFinite else { return nil }
            return CGPoint(x: landmark.point.x * frameSize.width, y: landmark.point.y * frameSize.height)
        }

        guard let wrist = point("wrist"), let middle = point("middle_mcp"),
              let index = point("index_mcp"), let little = point("little_mcp") else { return nil }

        let scale = wrist.distance(to: middle)
        guard scale >= min(frameSize.width, frameSize.height) * 0.035 else { return nil }
        self.wrist = wrist
        self.scale = scale
        palmCenter = CGPoint(x: (wrist.x + middle.x) / 2, y: (wrist.y + middle.y) / 2)
        palmWidth = index.distance(to: little)
        palmAxis = CGVector(dx: (middle.x - wrist.x) / scale, dy: (middle.y - wrist.y) / scale)

        func finger(_ name: String, joints: [String]) -> Finger? {
            let points = joints.map { point("\(name)_\($0)") }
            guard let base = points[0], let tip = points[3] else { return nil }
            let nearJoint = points[1]
            let farJoint = points[2]
            guard allowPartialJoints ? (nearJoint != nil || farJoint != nil) : (nearJoint != nil && farJoint != nil)
            else { return nil }
            return Finger(base: base, joint: nearJoint, distal: farJoint, tip: tip, scale: scale)
        }
        fingers = ["index", "middle", "ring", "little"].map { finger($0, joints: ["mcp", "pip", "dip", "tip"]) }
        thumb = finger("thumb", joints: ["cmc", "mp", "ip", "tip"])
        thumbKnuckle = point("thumb_mp")
        thumbTip = point("thumb_tip")
    }

    func forwardExtension(of finger: Finger) -> CGFloat {
        CGVector(dx: finger.tip.x - finger.base.x, dy: finger.tip.y - finger.base.y).dot(palmAxis)
    }

    func sidewaysDistance(to point: CGPoint) -> CGFloat {
        let offset = CGVector(dx: point.x - palmCenter.x, dy: point.y - palmCenter.y)
        return abs(palmAxis.cross(offset))
    }

    func showsSidewaysThumb(along index: CGVector) -> Bool {
        guard let thumbKnuckle, let thumbTip, sidewaysDistance(to: thumbTip) >= 0.69 * scale else { return false }
        let length = thumbKnuckle.distance(to: thumbTip)
        guard length >= 0.55 * scale else { return false }
        let direction = CGVector(dx: (thumbTip.x - thumbKnuckle.x) / length, dy: (thumbTip.y - thumbKnuckle.y) / length)
        return direction.dot(index) < 0.82
    }
}

private struct Finger {
    let base: CGPoint
    let joint: CGPoint?
    let distal: CGPoint?
    let tip: CGPoint
    let reach: CGFloat
    let reachRatio: CGFloat
    let direction: CGVector

    init?(base: CGPoint, joint: CGPoint?, distal: CGPoint?, tip: CGPoint, scale: CGFloat) {
        let points = [base, joint, distal, tip].compactMap { $0 }
        let length = zip(points, points.dropFirst()).reduce(CGFloat.zero) { $0 + $1.0.distance(to: $1.1) }
        let reach = base.distance(to: tip)
        guard length >= 0.18 * scale, reach > 0 else { return nil }
        self.base = base
        self.joint = joint
        self.distal = distal
        self.tip = tip
        self.reach = reach
        reachRatio = reach / length
        direction = CGVector(dx: (tip.x - base.x) / reach, dy: (tip.y - base.y) / reach)
    }

    var forwardReach: CGFloat? {
        joint.map { CGVector(dx: tip.x - $0.x, dy: tip.y - $0.y).dot(direction) }
    }

    var proximalDirection: CGVector? { joint.flatMap { unitVector(from: base, to: $0) } }
    var distalDirection: CGVector? { distal.flatMap { unitVector(from: $0, to: tip) } }

    private func unitVector(from start: CGPoint, to end: CGPoint) -> CGVector? {
        let length = start.distance(to: end)
        guard length > 0 else { return nil }
        return CGVector(dx: (end.x - start.x) / length, dy: (end.y - start.y) / length)
    }

    func project(_ point: CGPoint) -> (fraction: CGFloat, distance: CGFloat, point: CGPoint) {
        let displacement = CGVector(dx: point.x - base.x, dy: point.y - base.y)
        let projection = direction.dot(displacement)
        let closest = CGPoint(x: base.x + projection * direction.dx, y: base.y + projection * direction.dy)
        return (projection / reach, point.distance(to: closest), closest)
    }

    func intersection(with other: Finger) -> (CGFloat, CGFloat) {
        let determinant = direction.cross(other.direction)
        guard abs(determinant) > 0.01 else { return (.infinity, .infinity) }
        let delta = CGVector(dx: other.base.x - base.x, dy: other.base.y - base.y)
        return (
            delta.cross(other.direction) / determinant / reach,
            delta.cross(direction) / determinant / other.reach
        )
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}

extension CGVector {
    func dot(_ other: CGVector) -> CGFloat { dx * other.dx + dy * other.dy }
    func cross(_ other: CGVector) -> CGFloat { dx * other.dy - dy * other.dx }
}
