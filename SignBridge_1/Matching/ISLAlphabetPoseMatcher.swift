import CoreGraphics

/// Pose checks for specific ISLRTC chart entries. Distances use each hand's projected palm length.
enum ISLAlphabetPoseMatcher {
    typealias Assessment = ISLHandPoseMatcher.Assessment

    enum Shape: String {
        case a = "A", b = "B", c = "C", d = "D", e = "E", f = "F"
        case g = "G", j = "J", k = "K", l = "L", m = "M", n = "N", o = "O"
        case p = "P", q = "Q", r = "R", u = "U", z = "Z"

        init?(_ letter: ISLLetter) {
            self.init(rawValue: letter.rawValue)
        }

        var handCount: Int {
            switch self {
            case .c, .l, .o, .u: 1
            default: 2
            }
        }
    }

    static func assess(_ shape: Shape, pose: MultiHandPose, frameSize: CGSize) -> Assessment {
        guard !pose.isEmpty else { return .noHand }
        guard pose.handCount == shape.handCount else {
            return .incorrect(shape.handCount == 2
                ? "Bring both hands into view for this sign."
                : "Show one signing hand and lower the other.")
        }
        if shape == .p { return loopWithUprightIndex(pose.hands[0], pose.hands[1], frameSize: frameSize) }
        if shape == .z { return edgeContact(pose.hands[0], pose.hands[1], frameSize: frameSize) }
        if shape == .m || shape == .n { return straightFingersOnPalm(shape, pose: pose, frameSize: frameSize) }
        let primary = assessWithPalms(shape, pose: pose, frameSize: frameSize)
        guard primary != .matching, shape == .b || shape == .d else { return primary }
        let fallback = assessVisibleContacts(shape, pose.hands[0], pose.hands[1], frameSize: frameSize)
        if fallback == .matching { return fallback }
        if case .uncertain = primary { return fallback }
        return primary
    }

    private static func assessWithPalms(_ shape: Shape, pose: MultiHandPose, frameSize: CGSize) -> Assessment {
        let hands = pose.hands.compactMap { Hand($0, frameSize: frameSize, wristConfidence: shape == .k ? 0.45 : 0.50) }
        guard hands.count == shape.handCount else {
            return .uncertain("Keep your wrists and palms in view and move closer if needed.")
        }
        let hand = hands[0]
        switch shape {
        case .c, .o: return curvedHand(hand, closed: shape == .o)
        case .l, .u: return indexAndThumb(hand, raisedThumb: shape == .u)
        case .q: return bentIndexIntoLoop(hand, hands[1], scale: (hand.scale + hands[1].scale) / 2)
        default: return pair(shape, hand, hands[1])
        }
    }

    private static func assessVisibleContacts(_ shape: Shape, _ first: DetectedHand, _ second: DetectedHand,
                                              frameSize: CGSize) -> Assessment {
        guard let i = Index(first, frameSize: frameSize), let j = Index(second, frameSize: frameSize) else {
            return .uncertain("Show both index fingers from knuckle to fingertip.")
        }
        if shape == .b {
            guard let thumb = Hand.point("thumb_tip", in: first.landmarks, frameSize: frameSize),
                  let otherThumb = Hand.point("thumb_tip", in: second.landmarks, frameSize: frameSize) else {
                return .uncertain("Keep the thumbs visible at the contact point.")
            }
            // Normalize to the visible first segments of the curved index fingers.
            let scale = 0.90 * (i.firstLength + j.firstLength)
            guard scale >= 0.035 * min(frameSize.width, frameSize.height),
                  min(i.firstLength, j.firstLength) >= 0.55 * max(i.firstLength, j.firstLength) else {
                return .uncertain("Hold the two loops the same distance from the camera.")
            }
            guard i.bend <= 0.72, j.bend <= 0.72,
                  i.tip.distance(to: thumb) <= 0.558 * i.firstLength,
                  j.tip.distance(to: otherThumb) <= 0.558 * j.firstLength else {
                return .incorrect("Touch the thumb and index fingertip on each hand to form two loops.")
            }
            guard abs(i.base.x - j.base.x) >= 0.66 * scale, abs(i.base.y - j.base.y) <= 0.53 * scale,
                  i.direction.dot(j.direction) <= -0.54, i.tip.distance(to: j.tip) <= 0.27 * scale,
                  thumb.distance(to: otherThumb) <= 0.24 * scale else {
                return .incorrect("Bring the two loops together side by side.")
            }
            return .matching
        }
        let firstUpright = i.direction.dy > j.direction.dy
        let pointer = firstUpright ? first : second
        let curve = firstUpright ? j : i
        let curvedHand = firstUpright ? second : first
        guard let curveThumb = Hand.point("thumb_tip", in: curvedHand.landmarks, frameSize: frameSize) else {
            return .uncertain("Keep the curved hand's thumb visible at the upright finger.")
        }
        guard let hand = Hand(pointer, frameSize: frameSize), let index = hand.index, let folds = hand.innerFingers else {
            return .uncertain("Show the upright index finger and the curled fingers of that hand.")
        }
        guard index.pointsStraight, index.direction.dy >= 0.78, folds.allSatisfy({ $0.isFolded(on: hand) }) else {
            return .incorrect("Point one index straight up and curl the other fingers on that hand.")
        }
        let scale = hand.scale
        let opening = curve.tip.distance(to: curveThumb) / scale
        let offset = index.base.vector(to: curveThumb).divided(by: scale)
        guard index.tip.distance(to: curve.tip) <= 0.27 * scale,
              abs(index.base.x - curve.base.x) >= 0.61 * scale,
              abs(curve.direction.dx) >= 0.55, (0.37...1.20).contains(opening),
              abs(offset.cross(index.direction)) <= 0.40, (-0.48...0.62).contains(offset.dot(index.direction)) else {
            return .incorrect("Bring the curved index to the top of the upright finger and its thumb to the base.")
        }
        return .matching
    }

    private static func edgeContact(_ first: DetectedHand, _ second: DetectedHand, frameSize: CGSize) -> Assessment {
        guard let i = Index(first, frameSize: frameSize), let j = Index(second, frameSize: frameSize) else {
            return .uncertain("Keep both index fingertips and knuckles visible.")
        }
        let firstUpright = i.direction.dy > j.direction.dy
        let uprightHand = firstUpright ? first : second
        let upright = firstUpright ? i : j
        let horizontal = firstUpright ? j : i
        guard let middleTip = Hand.point("middle_tip", in: uprightHand.landmarks, frameSize: frameSize),
              let middleKnuckle = Hand.point("middle_mcp", in: uprightHand.landmarks, frameSize: frameSize) else {
            return .uncertain("Turn the upright hand so the camera can see its index and middle fingers.")
        }
        let scale = horizontal.length
        guard scale >= 0.035 * min(frameSize.width, frameSize.height), upright.direction.dy >= 0.82,
              (middleTip.y - middleKnuckle.y) >= 0.42 * scale, abs(horizontal.direction.dx) >= 0.89,
              upright.bend >= 0.70, horizontal.bend >= 0.74 else {
            return .incorrect("Hold one hand upright with its fingers extended and point the other index across.")
        }
        guard abs(upright.tip.vector(to: middleTip).cross(upright.direction)) <= 0.075 * scale else {
            return .incorrect("Turn the upright hand edge-on until its fingertips line up in the camera.")
        }
        let contact = upright.base.vector(to: horizontal.tip).divided(by: scale)
        let towardsPalm = horizontal.base.vector(to: upright.base).divided(by: horizontal.base.distance(to: upright.base))
        guard (-0.48...0.52).contains(contact.dot(upright.direction)),
              abs(contact.cross(upright.direction)) <= 0.38, horizontal.direction.dot(towardsPalm) >= 0.84 else {
            return .incorrect("Point the horizontal fingertip into the side of the upright hand near the knuckles.")
        }
        return .matching
    }

    private static func loopWithUprightIndex(_ first: DetectedHand, _ second: DetectedHand, frameSize: CGSize) -> Assessment {
        func endpoints(_ hand: DetectedHand) -> (joint: CGPoint, tip: CGPoint)? {
            guard let joint = Hand.point("index_pip", in: hand.landmarks, frameSize: frameSize),
                  let tip = Hand.point("index_tip", in: hand.landmarks, frameSize: frameSize) else { return nil }
            return (joint, tip)
        }
        guard let i = endpoints(first), let j = endpoints(second) else {
            return .uncertain("Keep both index fingertips and the curve of the upper index visible.")
        }
        let firstPointsUp = i.tip.y - i.joint.y > j.tip.y - j.joint.y
        let upright = firstPointsUp ? first : second
        let loop = firstPointsUp ? second : first
        let edge = firstPointsUp ? j : i
        guard let hand = Hand(upright, frameSize: frameSize), let index = hand.index, let folds = hand.innerFingers,
              let thumbTip = Hand.point("thumb_tip", in: loop.landmarks, frameSize: frameSize) else {
            return .uncertain("Keep the pointing hand and the upper thumb and index fingertips visible.")
        }
        guard index.pointsStraight, index.direction.dy >= 0.87, folds.allSatisfy({ $0.isFolded(on: hand) }) else {
            return .incorrect("Point one index straight up and curl the other fingers on that hand.")
        }
        // The upper palm can be occluded. Measure the visible loop against the upright palm.
        guard edge.tip.distance(to: thumbTip) <= 0.28 * hand.scale,
              edge.joint.y - index.tip.y >= 0.20 * hand.scale else {
            return .incorrect("Curve the upper index down until its tip meets the thumb.")
        }
        guard index.tip.distance(to: edge.tip) <= 0.30 * hand.scale else {
            return .incorrect("Bring that loop to the tip of the upright index finger.")
        }
        return .matching
    }

    private static func indexAndThumb(_ hand: Hand, raisedThumb: Bool) -> Assessment {
        guard let index = hand.index, let thumb = hand.thumb, let folds = hand.innerFingers,
              let palmWidth = hand.palmWidth else {
            return .uncertain("Keep the index fingertip, thumb, and curled fingers visible.")
        }
        guard index.pointsStraight, folds.allSatisfy({ $0.isFolded(on: hand, allowProjectedBend: true) }) else {
            return .incorrect("Straighten only your index finger and curl the other three fingers.")
        }
        guard index.direction.dy >= 0.60 else { return .incorrect("Point your index finger upward.") }
        guard palmWidth >= (raisedThumb ? 0.33 : 0.41) else {
            return .uncertain("Turn your palm until the camera can see both edges of your hand.")
        }
        let sideways = abs(hand.axis.cross(hand.wrist.vector(to: thumb.tip))) / hand.scale
        let thumbHint = "Extend your thumb out to the side."
        guard sideways >= 0.60, thumb.length >= 0.35 * hand.scale else {
            return .incorrect(raisedThumb ? "Lift your thumb away from the curled fingers." : thumbHint)
        }
        let alignment = thumb.direction.dot(index.direction)
        let height = index.direction.dot(index.base.vector(to: thumb.tip)) / hand.scale
        if raisedThumb {
            guard alignment >= 0.75, height >= 0.33 else {
                return .incorrect("Point the thumb upward beside the index finger and leave a gap.")
            }
        } else {
            guard abs(alignment) <= 0.62, height <= 0.23 else {
                return .incorrect("Keep the thumb sideways and the index up to form an L.")
            }
        }
        return .matching
    }

    private static func curvedHand(_ hand: Hand, closed: Bool) -> Assessment {
        guard let index = hand.index, let thumb = hand.thumb, let middleTip = hand.point("middle_tip") else {
            return .uncertain("Turn the hand slightly until the thumb and curved fingertips are visible.")
        }
        let scale = hand.scale
        guard index.firstLength >= 0.29 * scale, index.lastLength >= 0.17 * scale,
              thumb.length >= 0.25 * scale, index.tip.distance(to: middleTip) <= 0.40 * scale,
              index.bend <= (closed ? 0.71 : 0.91) else {
            return .incorrect("Curve the index and middle fingers together around the thumb.")
        }
        let gap = index.tip.distance(to: thumb.tip) / scale
        let alignment = index.direction.dot(thumb.direction)
        let reach = index.firstDirection.dot(hand.wrist.vector(to: index.tip)) / scale
        if closed {
            guard let width = hand.palmWidth, width <= 0.23 else {
                return .uncertain("Turn your hand sideways so the rounded opening is visible.")
            }
            guard gap <= 0.25 else { return .incorrect("Bring the curved fingertips to the thumb to close the O.") }
            guard alignment >= 0.20, index.length >= 0.43 * scale, reach >= 0.58 else {
                return .incorrect("Keep the fingers curved out in a round loop.")
            }
        } else {
            guard (0.34...1.40).contains(gap) else {
                return .incorrect("Leave an opening between the fingertips and thumb.")
            }
            guard alignment >= 0.63, index.bend >= 0.10, index.length >= 0.50 * scale, reach >= 0.65 else {
                return .incorrect("Aim the curved fingertips and thumb in the same direction.")
            }
        }
        return .matching
    }

    private static func pair(_ shape: Shape, _ first: Hand, _ second: Hand) -> Assessment {
        let sizeRatio = min(first.scale, second.scale) / max(first.scale, second.scale)
        let scale = (first.scale + second.scale) / 2
        guard sizeRatio >= 0.48 else { return .uncertain("Keep both hands at a similar distance from the camera.") }
        guard first.wrist.distance(to: second.wrist) <= 3.9 * scale else {
            return .incorrect("Bring your hands closer together.")
        }
        guard let i = first.index, let j = second.index else {
            return .uncertain("Keep both index fingers and their knuckles visible.")
        }
        let gap = abs(first.knuckle.x - second.knuckle.x) / scale
        let height = abs(first.knuckle.y - second.knuckle.y) / scale
        let tips = i.tip.distance(to: j.tip) / scale

        switch shape {
        case .a, .g:
            guard let folds = first.innerFingers, let otherFolds = second.innerFingers else {
                return .uncertain("Keep the curled fingers on both hands visible.")
            }
            if shape == .g {
                guard i.bend <= -0.64, j.bend <= -0.64,
                      folds.allSatisfy({ $0.advance(on: first) <= 0.46 }),
                      otherFolds.allSatisfy({ $0.advance(on: second) <= 0.46 }) else {
                    return .incorrect("Curl the fingers into two closed fists.")
                }
                guard gap <= 0.73, (0.60...1.85).contains(height),
                      first.axis.dx * second.axis.dx <= -0.40,
                      min(abs(first.axis.dx), abs(second.axis.dx)) >= 0.58 else {
                    return .incorrect("Stack one fist above the other with the wrists on opposite sides.")
                }
            } else {
                guard i.advance(on: first) <= 0.30, j.advance(on: second) <= 0.30,
                      folds.allSatisfy({ $0.advance(on: first) <= 0.38 }),
                      otherFolds.allSatisfy({ $0.advance(on: second) <= 0.38 }) else {
                    return .incorrect("Curl the fingers into two fists and keep the thumbs free.")
                }
                guard let t = first.thumb, let u = second.thumb else {
                    return .uncertain("Keep both thumbs visible as you bring them together.")
                }
                let horizontal = first.wrist.x < second.wrist.x ? 1.0 : -1.0
                guard t.tip.distance(to: u.tip) <= 0.29 * scale, gap >= 0.57, height <= 0.63,
                      t.direction.dx * horizontal >= 0.25, u.direction.dx * horizontal <= -0.25,
                      i.tip.distance(to: t.tip) >= 0.41 * first.scale,
                      j.tip.distance(to: u.tip) >= 0.41 * second.scale else {
                    return .incorrect("Face the fists side by side and meet in the middle with the two thumb tips.")
                }
            }
        case .b:
            guard let t = first.thumb, let u = second.thumb else {
                return .uncertain("Keep both index fingertips and thumbs visible.")
            }
            guard makesLoop(i, t, on: first), makesLoop(j, u, on: second) else {
                return .incorrect("Touch the thumb and index fingertip on each hand to form two loops.")
            }
            let loopGap = min(i.tip.distance(to: u.tip), j.tip.distance(to: t.tip), t.tip.distance(to: u.tip)) / scale
            guard tips <= 0.27, loopGap <= 0.21, i.direction.dot(j.direction) <= -0.54,
                  gap >= 0.68, height <= 0.56 else {
                return .incorrect("Bring the two loops together side by side.")
            }
        case .e, .f:
            guard let folds = first.innerFingers, let otherFolds = second.innerFingers else {
                return .uncertain("Keep the middle fingers and both sets of fingertips in view.")
            }
            guard i.pointsStraight, j.pointsStraight else {
                return .incorrect("Straighten both index fingers.")
            }
            if shape == .e {
                guard folds.allSatisfy({ $0.isFolded(on: first) }),
                      otherFolds.allSatisfy({ $0.isFolded(on: second) }) else {
                    return .incorrect("Curl the three fingers below each raised index finger.")
                }
                let horizontal = i.base.x < j.base.x ? 1.0 : -1.0
                guard gap >= 0.60, i.direction.dx * horizontal >= 0.23, j.direction.dx * horizontal <= -0.23,
                      min(i.direction.dy, j.direction.dy) >= 0.14 else {
                    return .incorrect("Angle both index fingers upward and toward each other.")
                }
                guard tips <= 0.19 else { return .incorrect("Meet the two index fingertips to form the roof.") }
            } else {
                guard folds[0].advance(on: first) >= 0.48, otherFolds[0].advance(on: second) >= 0.48,
                      folds.dropFirst().allSatisfy({ $0.advance(on: first) <= 0.32 }),
                      otherFolds.dropFirst().allSatisfy({ $0.advance(on: second) <= 0.32 }),
                      folds[0].tip.distance(to: i.tip) <= 0.47 * first.scale,
                      otherFolds[0].tip.distance(to: j.tip) <= 0.47 * second.scale else {
                    return .incorrect("Extend the index and middle fingers together and curl the other two.")
                }
                let determinant = i.direction.cross(j.direction)
                let offset = i.base.vector(to: j.base)
                guard abs(determinant) >= 0.35,
                      (0.16...1.16).contains(offset.cross(j.direction) / determinant / i.length),
                      (0.16...1.16).contains(offset.cross(i.direction) / determinant / j.length) else {
                    return .incorrect("Cross the two pairs of fingers over each other.")
                }
            }
        case .d:
            let (upright, straight, curve, bent) = i.direction.dy > j.direction.dy
                ? (first, i, second, j) : (second, j, first, i)
            guard let folds = upright.innerFingers, let thumb = curve.thumb else {
                return .uncertain("Keep the curled fingers and the curved hand's thumb visible.")
            }
            guard straight.pointsStraight, straight.direction.dy >= 0.78,
                  folds.allSatisfy({ $0.isFolded(on: upright) }) else {
                return .incorrect("Point one index straight up and curl the other fingers on that hand.")
            }
            guard tips <= 0.27, gap >= 0.61, height >= 0.42 else {
                return .incorrect("Bring the curved hand against the tip of the upright index finger.")
            }
            let opening = bent.tip.distance(to: thumb.tip) / curve.scale
            let offset = straight.base.vector(to: thumb.tip)
            let vertical = offset.dot(straight.direction) / upright.scale
            guard (0.37...1.20).contains(opening), abs(bent.direction.dx) >= 0.55,
                  abs(offset.cross(straight.direction)) <= 0.40 * upright.scale,
                  (-0.48...0.62).contains(vertical) else {
                return .incorrect("Keep the curved side open and bring its thumb down to the upright finger.")
            }
        case .j:
            return crossedIndexOnL(first, second)
        case .k:
            return indexAgainstBentIndex(first, second, scale: scale)
        case .r:
            return hookedIndexOnPalm(first, second)
        default:
            return .unsupported
        }
        return .matching
    }

    private static func bentIndexIntoLoop(_ first: Hand, _ second: Hand, scale: CGFloat) -> Assessment {
        guard min(first.scale, second.scale) >= 0.48 * max(first.scale, second.scale) else {
            return .uncertain("Keep both hands at a similar distance from the camera.")
        }
        guard let af = first.innerFingers, let bf = second.innerFingers else {
            return .uncertain("Keep the curved fingers, both index fingertips, and the thumb contact visible.")
        }
        let firstOpens = af.allSatisfy { $0.advance(on: first) >= 0.34 }
        let secondOpens = bf.allSatisfy { $0.advance(on: second) >= 0.34 }
        guard firstOpens != secondOpens else {
            return .incorrect("Keep the three fingers of the curved hand raised and curl them on the other hand.")
        }
        let (loopHand, pointerHand, pointerFolds) = firstOpens ? (first, second, bf) : (second, first, af)
        guard let loopIndex = loopHand.index, let loopThumb = loopHand.thumb,
              let pointer = pointerHand.index ?? pointerHand.indexWithOccludedTip else {
            return .uncertain("Keep both index fingers and the curved hand's thumb visible at the contact point.")
        }
        guard makesLoop(loopIndex, loopThumb, on: loopHand) else {
            return .incorrect("Curve the upper hand around until its index fingertip meets the thumb.")
        }
        guard pointer.bend <= 0.48,
              pointerFolds.allSatisfy({ $0.isFolded(on: pointerHand, allowProjectedBend: true) }) else {
            return .incorrect("Bend the other index finger and curl its remaining fingers.")
        }
        guard loopIndex.tip.distance(to: pointer.tip) <= 0.36 * scale,
              loopIndex.direction.dot(pointer.direction) <= -0.50 else {
            return .incorrect("Bring the bent index fingertip to the lower edge of the curved hand.")
        }
        return .matching
    }

    private static func indexAgainstBentIndex(_ first: Hand, _ second: Hand, scale: CGFloat) -> Assessment {
        guard let a = first.index, let b = second.index else {
            return .uncertain("Keep both index fingers visible, including the bend in the upper finger.")
        }
        let (upright, straight, upper, bent) = a.direction.dy > b.direction.dy
            ? (first, a, second, b) : (second, b, first, a)
        guard let uprightFolds = upright.innerFingers, let upperFolds = upper.innerFingers,
              let upperThumbTip = upper.point("thumb_tip") else {
            return .uncertain("Show both sets of curled fingers and the upper hand’s thumb.")
        }
        guard straight.pointsStraight, straight.direction.dy >= 0.73,
              uprightFolds.allSatisfy({ $0.isFolded(on: upright, allowProjectedBend: true) }) else {
            return .incorrect("Point the lower index vertically and curl its other fingers.")
        }
        guard bent.direction.dy <= -0.64, bent.bend <= 0.87,
              upperFolds.allSatisfy({ $0.isFolded(on: upper, allowProjectedBend: true) }) else {
            return .incorrect("Angle the upper index down, bending it while curling the other fingers.")
        }
        let joint = straight.base.vector(to: bent.joint).divided(by: straight.length)
        guard (0.35...0.86).contains(joint.dot(straight.direction)),
              abs(joint.cross(straight.direction)) <= 0.39,
              bent.joint.y - bent.tip.y >= 0.16 * scale,
              bent.tip.distance(to: upperThumbTip) <= 0.74 * upper.scale else {
            return .incorrect("Bring the bend of the upper index to the side of the upright index, with the upper thumb tucked below.")
        }
        return .matching
    }

    private static func isOpenPalm(_ hand: Hand) -> Bool {
        guard let index = hand.index, let fingers = hand.innerFingers else { return false }
        return hand.axis.dy >= 0.52 && index.pointsStraight && index.advance(on: hand) >= 0.46
            && (hand.palmWidth ?? 0) >= 0.37
            && fingers.allSatisfy { $0.advance(on: hand) >= 0.40 }
    }

    private static func onPalm(_ point: CGPoint, _ palm: Hand) -> Bool {
        let offset = palm.knuckle.vector(to: point).divided(by: palm.scale)
        return (-1.04...0.47).contains(offset.dot(palm.axis)) && abs(offset.cross(palm.axis)) <= 0.43
    }

    private static func hookedIndexOnPalm(_ first: Hand, _ second: Hand) -> Assessment {
        let firstOpen = isOpenPalm(first)
        guard firstOpen != isOpenPalm(second) else {
            return .incorrect("Show one upright open palm, with its fingertips visible above the other hand.")
        }
        let (palm, signing) = firstOpen ? (first, second) : (second, first)
        guard let index = signing.index, let fingers = signing.innerFingers else {
            return .uncertain("Show the fingers touching the palm and the fingers curled out of the way.")
        }
        guard index.bend <= 0.35 && index.firstLength >= 0.27 * signing.scale,
              fingers.allSatisfy({ $0.isFolded(on: signing, allowProjectedBend: true) }) else {
            return .incorrect("Make a hook with your index finger and curl the other three.")
        }
        guard onPalm(index.tip, palm), onPalm(index.joint, palm) else {
            return .incorrect("Place the hooked index against the center of the open palm.")
        }
        return .matching
    }

    private static func straightFingersOnPalm(_ shape: Shape, pose: MultiHandPose, frameSize: CGSize) -> Assessment {
        let palms = pose.hands.enumerated().compactMap { offset, hand -> (Int, Hand)? in
            guard let geometry = Hand(hand, frameSize: frameSize), isOpenPalm(geometry) else { return nil }
            return (offset, geometry)
        }
        guard palms.count == 1, let (palmIndex, palm) = palms.first else {
            return .uncertain("Show one upright open palm with its fingers visible, and curl the unused fingers on the other hand.")
        }
        // The signing wrist often disappears behind the receiving palm. Contact is
        // measured in the receiving palm's coordinate system using visible fingers.
        let signing = pose.hands[1 - palmIndex].landmarks
        let required = shape == .m ? 3 : 2
        let hint = shape == .m
            ? "Lay the straight index, middle, and ring fingers across the palm. Curl the little finger."
            : "Lay only the straight index and middle fingers across the palm. Curl the ring and little fingers."
        for (index, name) in ["index", "middle", "ring", "little"].enumerated() {
            let extended = index < required
            func point(_ joint: String, minimum: Float = 0.50) -> CGPoint? {
                Hand.point(name + "_" + joint, in: signing, frameSize: frameSize, minimum: minimum)
            }
            guard let base = point("mcp"), let near = point("pip"), let far = point("dip"),
                  let tip = point("tip", minimum: extended ? 0.49 : 0.42) else {
                return .uncertain("Keep the fingertips in view so the camera can tell which fingers touch the palm.")
            }
            let finger = Fold(base: base, tip: tip, near: near, far: far)
            let reach = base.distance(to: tip) / palm.scale
            if extended {
                guard reach >= 0.48, finger.isStraight, onPalm(tip, palm) else { return .incorrect(hint) }
            } else {
                guard reach <= 0.48, !finger.isStraight, !onPalm(tip, palm) else { return .incorrect(hint) }
            }
        }
        return .matching
    }

    private static func crossedIndexOnL(_ first: Hand, _ second: Hand) -> Assessment {
        guard let a = first.index, let b = second.index,
              let af = first.innerFingers, let bf = second.innerFingers else {
            return .uncertain("Keep both index fingers, thumbs, and curled fingers visible.")
        }
        let firstThumb = first.thumb.map { abs(first.axis.cross(first.wrist.vector(to: $0.tip))) / first.scale } ?? 0
        let secondThumb = second.thumb.map { abs(second.axis.cross(second.wrist.vector(to: $0.tip))) / second.scale } ?? 0
        let (lHand, lIndex, lFolds, lThumb, pointer, pIndex, pFolds): (Hand, Index, [Fold], Segment?, Hand, Index, [Fold]) = firstThumb > secondThumb
            ? (first, a, af, first.thumb, second, b, bf) : (second, b, bf, second.thumb, first, a, af)
        guard let lThumb else { return .uncertain("Keep the thumb of the L hand visible.") }
        guard lIndex.pointsStraight, pIndex.pointsStraight,
              lFolds.allSatisfy({ $0.isFolded(on: lHand, allowProjectedBend: true) }),
              pFolds.allSatisfy({ $0.isFolded(on: pointer, allowProjectedBend: true) }) else {
            return .incorrect("Straighten both index fingers and curl the other three fingers on each hand.")
        }
        let thumbSide = abs(lHand.axis.cross(lHand.wrist.vector(to: lThumb.tip))) / lHand.scale
        guard thumbSide >= 0.58 else { return .incorrect("Extend one thumb sideways to form an L.") }
        guard lIndex.tip.distance(to: lThumb.tip) >= 0.88 * lHand.scale else {
            return .incorrect("Open the thumb and index finger into a clear L shape.")
        }
        if let pointerThumb = pointer.thumb,
           abs(pointer.axis.cross(pointer.wrist.vector(to: pointerThumb.tip))) >= 0.64 * pointer.scale {
            return .incorrect("Keep the pointing hand’s thumb tucked in. Extend only the thumb that forms the L.")
        }
        let determinant = lIndex.direction.cross(pIndex.direction)
        let offset = lIndex.base.vector(to: pIndex.base)
        guard abs(determinant) >= 0.45, lIndex.direction.dot(pIndex.direction) <= -0.12,
              (0.50...1.00).contains(offset.cross(pIndex.direction) / determinant / lIndex.length),
              (0.56...1.08).contains(offset.cross(lIndex.direction) / determinant / pIndex.length) else {
            return .incorrect("Bring the other index across the end of the L's index finger.")
        }
        return .matching
    }

    private static func makesLoop(_ index: Index, _ thumb: Segment, on hand: Hand) -> Bool {
        index.tip.distance(to: thumb.tip) <= 0.30 * hand.scale && index.bend <= 0.76
            && index.firstLength >= 0.28 * hand.scale
    }

    private struct Hand {
        let landmarks: [String: HandLandmark]
        let frameSize: CGSize
        let wrist: CGPoint
        let knuckle: CGPoint
        let axis: CGVector
        let scale: CGFloat

        init?(_ hand: DetectedHand, frameSize: CGSize, wristConfidence: Float = 0.50) {
            guard frameSize.width > 0, frameSize.height > 0,
                  let wrist = Self.point("wrist", in: hand.landmarks, frameSize: frameSize, minimum: wristConfidence),
                  let base = Self.point("middle_mcp", in: hand.landmarks, frameSize: frameSize) else { return nil }
            let scale = wrist.distance(to: base)
            guard scale >= min(frameSize.width, frameSize.height) * 0.035 else { return nil }
            landmarks = hand.landmarks
            self.frameSize = frameSize
            self.wrist = wrist
            knuckle = base
            axis = wrist.vector(to: base).divided(by: scale)
            self.scale = scale
        }

        func point(_ key: String) -> CGPoint? {
            Self.point(key, in: landmarks, frameSize: frameSize)
        }

        static func point(_ key: String, in landmarks: [String: HandLandmark], frameSize: CGSize,
                          minimum: Float = 0.50) -> CGPoint? {
            guard let landmark = landmarks[key], landmark.confidence >= minimum,
                  landmark.point.x.isFinite, landmark.point.y.isFinite else { return nil }
            return CGPoint(x: landmark.point.x * frameSize.width, y: landmark.point.y * frameSize.height)
        }

        var index: Index? {
            guard let base = point("index_mcp"), let bend = point("index_pip"), let tip = point("index_tip") else { return nil }
            return Index(base: base, joint: bend, tip: tip, scale: scale)
        }

        // Q's contact tends to obscure the pointer's tip. Accept Vision's lower-confidence
        // tip only when its separately detected distal joint corroborates the location.
        var indexWithOccludedTip: Index? {
            guard let base = point("index_mcp"), let bend = point("index_pip"), let distal = point("index_dip"),
                  let landmark = landmarks["index_tip"], landmark.confidence >= 0.35,
                  landmark.point.x.isFinite, landmark.point.y.isFinite else { return nil }
            let tip = CGPoint(x: landmark.point.x * frameSize.width, y: landmark.point.y * frameSize.height)
            guard distal.distance(to: tip) <= 0.24 * scale,
                  bend.distance(to: distal) >= 0.10 * scale else { return nil }
            return Index(base: base, joint: bend, tip: tip, scale: scale)
        }

        var thumb: Segment? {
            guard let base = point("thumb_mp"), let tip = point("thumb_tip") else { return nil }
            return Segment(base: base, tip: tip)
        }

        var innerFingers: [Fold]? {
            let folds = ["middle", "ring", "little"].compactMap { name -> Fold? in
                guard let base = point(name + "_mcp"), let tip = point(name + "_tip") else { return nil }
                return Fold(base: base, tip: tip, near: point(name + "_pip"), far: point(name + "_dip"))
            }
            return folds.count == 3 ? folds : nil
        }

        var palmWidth: CGFloat? {
            guard let near = point("index_mcp"), let far = point("little_mcp") else { return nil }
            return abs(axis.cross(near.vector(to: far))) / scale
        }
    }

    private struct Index {
        let base: CGPoint
        let joint: CGPoint
        let tip: CGPoint
        let scale: CGFloat

        init(base: CGPoint, joint: CGPoint, tip: CGPoint, scale: CGFloat) {
            self.base = base
            self.joint = joint
            self.tip = tip
            self.scale = scale
        }

        init?(_ hand: DetectedHand, frameSize: CGSize) {
            guard let base = Hand.point("index_mcp", in: hand.landmarks, frameSize: frameSize),
                  let joint = Hand.point("index_pip", in: hand.landmarks, frameSize: frameSize),
                  let tip = Hand.point("index_tip", in: hand.landmarks, frameSize: frameSize) else { return nil }
            self.init(base: base, joint: joint, tip: tip, scale: base.distance(to: tip))
        }

        var length: CGFloat { base.distance(to: tip) }
        var firstLength: CGFloat { base.distance(to: joint) }
        var lastLength: CGFloat { joint.distance(to: tip) }
        var direction: CGVector { base.vector(to: tip).divided(by: length) }
        var firstDirection: CGVector { base.vector(to: joint).divided(by: firstLength) }
        var bend: CGFloat { firstDirection.dot(joint.vector(to: tip).divided(by: lastLength)) }
        var pointsStraight: Bool { length >= 0.55 * scale && bend >= 0.62 && length >= 0.85 * (firstLength + lastLength) }

        func advance(on hand: Hand) -> CGFloat {
            hand.axis.dot(base.vector(to: tip)) / scale
        }
    }

    private struct Segment {
        let base: CGPoint
        let tip: CGPoint

        var length: CGFloat { base.distance(to: tip) }
        var direction: CGVector { base.vector(to: tip).divided(by: length) }
    }

    private struct Fold {
        let base: CGPoint
        let tip: CGPoint
        let near: CGPoint?
        let far: CGPoint?

        var isStraight: Bool {
            guard let near, let far else { return false }
            return base.distance(to: tip) >= 0.84 * (base.distance(to: near) + near.distance(to: far) + far.distance(to: tip))
        }

        func advance(on hand: Hand) -> CGFloat { hand.axis.dot(base.vector(to: tip)) / hand.scale }

        func isFolded(on hand: Hand, allowProjectedBend: Bool = false) -> Bool {
            let reach = advance(on: hand)
            if reach <= 0.26 { return true }
            guard allowProjectedBend, reach <= 0.63, let near, let far else { return false }
            let path = base.distance(to: near) + near.distance(to: far) + far.distance(to: tip)
            return base.distance(to: tip) <= 0.72 * path
        }
    }
}

private extension CGPoint {
    func vector(to other: CGPoint) -> CGVector {
        CGVector(dx: other.x - x, dy: other.y - y)
    }
}

private extension CGVector {
    func divided(by length: CGFloat) -> CGVector {
        length > 0 ? CGVector(dx: dx / length, dy: dy / length) : .zero
    }
}
