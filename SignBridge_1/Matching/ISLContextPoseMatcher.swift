import CoreGraphics
import Foundation

/// Face coordinates are measured in the same upright, mirrored Vision buffer as the hands.
/// No depth or physical contact is inferred from a projected landmark overlap.
struct ISLFaceGeometry {
    let bounds: CGRect
    let nose: CGPoint
    let mouth: CGPoint
    let leftEye: CGPoint
    let rightEye: CGPoint
}

/// Requires an observed approach before the usual eight-frame stationary confirmation.
/// History belongs to a single practice attempt, and expires on dropped face/hand evidence.
struct ISLCheekApproach {
    private var history: [(time: TimeInterval, distance: CGFloat)] = []
    private var lastTime: TimeInterval?
    private var handID: Int?
    private var size: CGSize?
    private var approached = false

    mutating func assess(pose: MultiHandPose, size: CGSize, face: ISLFaceGeometry?, at time: TimeInterval) -> ISLHandPoseMatcher.Assessment {
        if lastTime.map({ time <= $0 || time - $0 > 0.28 }) ?? true || self.size != size || handID != pose.hands.first?.id {
            history.removeAll(); approached = false
        }
        lastTime = time; self.size = size; handID = pose.hands.first?.id
        let assessment = ISLContextPoseMatcher.assess(.i, pose: pose, size: size, face: face)
        guard let face, pose.handCount == 1,
              let tip = pose.hands[0].landmarks["index_tip"], tip.confidence >= 0.50,
              let hand = ISLContextPoseMatcher.Hand(pose.hands[0], size: size),
              let index = hand.finger("index"), ISLContextPoseMatcher.Hand.straightness(index) >= 0.84,
              hand.folded(["middle", "ring", "little"]) == true else {
            history.removeAll(); approached = false
            return assessment
        }
        func pixels(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * size.width, y: point.y * size.height) }
        let eyeWidth = pixels(face.leftEye).distance(to: pixels(face.rightEye))
        guard eyeWidth > 0 else { history.removeAll(); approached = false; return assessment }
        let sign: CGFloat = tip.point.x < face.nose.x ? -1 : 1
        let cheek = CGPoint(x: face.nose.x * size.width + sign * eyeWidth * 0.55,
                            y: (face.nose.y + face.mouth.y) * size.height / 2)
        let distance = pixels(tip.point).distance(to: cheek) / eyeWidth
        history.removeAll { time - $0.time > 1.2 }
        if assessment == .matching {
            if history.count >= 3, let first = history.first, time - first.time >= 0.12,
               first.distance - distance >= 0.25 { approached = true }
            if !approached { history.append((time, distance)); return .close("Move the pointing index toward the cheek beside your nose, then hold.") }
        } else {
            approached = false
        }
        history.append((time, distance))
        return assessment
    }
}

private extension CGPoint {
    func vector(to point: CGPoint) -> CGVector { CGVector(dx: point.x - x, dy: point.y - y) }
}
private extension CGVector {
    var normalized: CGVector {
        let length = hypot(dx, dy)
        return length > 0 ? CGVector(dx: dx / length, dy: dy / length) : .zero
    }
}

enum ISLContextPoseMatcher {
    typealias Assessment = ISLHandPoseMatcher.Assessment

    static func supports(_ letter: ISLLetter) -> Bool { [.i, .y].contains(letter) }

    struct Hand {
        let points: [String: CGPoint]
        let scale: CGFloat
        init?(_ hand: DetectedHand, size: CGSize) {
            points = hand.landmarks.filter {
                $0.value.confidence >= 0.45 && $0.value.point.x.isFinite && $0.value.point.y.isFinite
            }.mapValues { CGPoint(x: $0.point.x * size.width, y: $0.point.y * size.height) }
            guard let wrist = points["wrist"], let middle = points["middle_mcp"] else { return nil }
            scale = wrist.distance(to: middle)
            guard scale >= min(size.width, size.height) * 0.035 else { return nil }
        }
        func finger(_ name: String) -> [CGPoint]? {
            let joints = ["mcp", "pip", "dip", "tip"].compactMap { points[name + "_" + $0] }
            return joints.count == 4 ? joints : nil
        }
        func folded(_ names: [String]) -> Bool? {
            guard let wrist = points["wrist"], let middle = points["middle_mcp"] else { return nil }
            let axis = wrist.vector(to: middle).normalized
            var folded = true
            for name in names {
                guard let base = points[name + "_mcp"], let tip = points[name + "_tip"] else { return nil }
                folded = folded && base.vector(to: tip).dot(axis) < 0.26 * scale
            }
            return folded
        }
        static func straightness(_ p: [CGPoint]) -> CGFloat {
            let length = zip(p, p.dropFirst()).reduce(CGFloat.zero) { $0 + $1.0.distance(to: $1.1) }
            return length > 0 ? p[0].distance(to: p[3]) / length : 0
        }
    }

    static func assess(_ letter: ISLLetter, pose: MultiHandPose, size: CGSize,
                       face: ISLFaceGeometry? = nil) -> Assessment {
        guard !pose.isEmpty else { return .noHand }
        guard pose.handCount == (letter == .i ? 1 : 2) else {
            return .incorrect(letter == .i ? "Show only the hand pointing to your cheek." : "Bring both hands into view.")
        }
        let hands = pose.hands.compactMap { Hand($0, size: size) }
        guard hands.count == pose.handCount else { return .uncertain("Keep both wrists and finger bases visible.") }
        switch letter {
        case .i: return cheek(hands[0], face: face, size: size)
        case .s: return littleHooks(hands[0], hands[1])
        case .y:
            let a = web(hands[0], pointer: hands[1])
            return a == .matching ? a : web(hands[1], pointer: hands[0])
        default: return .unsupported
        }
    }

    private static func cheek(_ hand: Hand, face: ISLFaceGeometry?, size: CGSize) -> Assessment {
        guard let index = hand.finger("index"), let folded = hand.folded(["middle", "ring", "little"]) else {
            return .uncertain("Show your pointing index and curled fingers beside your cheek.")
        }
        guard Hand.straightness(index) >= 0.84, index[0].distance(to: index[3]) >= 0.60 * hand.scale, folded else {
            return .incorrect("Extend only your index finger and curl the other three fingers.")
        }
        guard let face else { return .uncertain("Show your whole face, eyes, nose, and mouth beside the pointing hand.") }
        func pixel(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        let nose = pixel(face.nose), mouth = pixel(face.mouth)
        let eyes = [pixel(face.leftEye), pixel(face.rightEye)]
        let eyeSpan = eyes[0].distance(to: eyes[1])
        guard eyeSpan > 0.03 * min(size.width, size.height), nose.y > mouth.y,
              eyes.allSatisfy({ $0.y > nose.y }), abs(eyes[0].y - eyes[1].y) < 0.25 * eyeSpan else {
            return .uncertain("Face the camera upright so both cheeks can be measured.")
        }
        let tip = index[3]
        let side = (tip.x - nose.x) / eyeSpan
        let height = (tip.y - mouth.y) / (nose.y - mouth.y)
        guard (0.30...0.90).contains(abs(side)), (0.05...1.15).contains(height) else {
            return .incorrect("Point beside your nose on the cheek, above the corner of your mouth.")
        }
        let direction = index[0].vector(to: tip).normalized
        guard direction.dx * side < -0.35, direction.dy > -0.35 else {
            return .incorrect("Aim the index inward toward the cheek from the side.")
        }
        return .matching
    }

    private static func littleHooks(_ a: Hand, _ b: Hand) -> Assessment {
        guard let i = a.finger("little"), let j = b.finger("little"),
              let af = a.folded(["index", "middle", "ring"]),
              let bf = b.folded(["index", "middle", "ring"]) else {
            return .uncertain("Turn the linked little fingers toward the camera so both bends and tips are visible.")
        }
        let scale = (a.scale + b.scale) / 2
        guard af, bf, Hand.straightness(i) < 0.80, Hand.straightness(j) < 0.80 else {
            return .incorrect("Make two loose fists and curve both little fingers into hooks.")
        }
        guard min(a.scale, b.scale) / max(a.scale, b.scale) > 0.55,
              abs(i[0].y - j[0].y) > 0.65 * scale,
              i[0].vector(to: i[1]).normalized.dot(j[0].vector(to: j[1]).normalized) < -0.45 else {
            return .incorrect("Place one fist above the other, with the little fingers pointing toward each other.")
        }
        // Require two separately observed distal segments crossing, rather than proximity alone.
        guard crossing(i[2], i[3], j[2], j[3]),
              i[3].distance(to: j[2]) < 0.40 * scale,
              j[3].distance(to: i[2]) < 0.40 * scale else {
            return .incorrect("Link the little-finger hooks and keep both tips visible at their crossing.")
        }
        return .matching
    }

    private static func web(_ open: Hand, pointer: Hand) -> Assessment {
        guard let index = open.finger("index"), let other = pointer.finger("index"),
              let thumb = open.points["thumb_tip"], let thumbBase = open.points["thumb_mp"],
              let folded = open.folded(["middle", "ring", "little"]),
              let otherFolded = pointer.folded(["middle", "ring", "little"]),
              let otherThumb = pointer.points["thumb_tip"] else {
            return .uncertain("Show both index fingers, the spread thumb, and the curled fingers.")
        }
        guard folded, otherFolded, Hand.straightness(index) >= 0.84, Hand.straightness(other) >= 0.84 else {
            return .incorrect("Extend both index fingers and curl the remaining fingers.")
        }
        let axis = index[0].vector(to: index[3]).normalized
        let opening = index[0].vector(to: thumb)
        guard abs(axis.cross(opening)) > 0.55 * open.scale,
              thumb.distance(to: thumbBase) > 0.30 * open.scale,
              pointer.points["middle_mcp"]!.distance(to: otherThumb) < 1.05 * pointer.scale else {
            return .incorrect("Spread one thumb away from its index; tuck the pointing hand's thumb.")
        }
        let delta = index[0].vector(to: other[3])
        let projection = delta.dot(axis) / open.scale
        let lateral = delta.cross(axis) / open.scale
        let thumbSide = opening.cross(axis) / open.scale
        guard (-0.70...0.10).contains(projection), lateral * (thumbSide > 0 ? 1 : -1) >= -0.16,
              abs(lateral) < 0.48,
              abs(axis.dot(other[0].vector(to: other[3]).normalized)) < 0.85 else {
            return .incorrect("Bring the other index into the base of the thumb-index opening, below the raised index.")
        }
        return .matching
    }

    private static func crossing(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        let u = a.vector(to: b), v = c.vector(to: d), delta = a.vector(to: c)
        let determinant = u.cross(v)
        guard abs(determinant) > 0.001 else { return false }
        return (0.05...0.95).contains(delta.cross(v) / determinant)
            && (0.05...0.95).contains(delta.cross(u) / determinant)
    }
}
