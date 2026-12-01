//
//  ISLLetter.swift
//  SignBridge_1
//
//  Created by KIET2 on 23/10/26.
//

/// An English letter in the ISLRTC fingerspelling alphabet.
/// Uppercase raw values are also the existing saved progress keys.
enum ISLLetter: String, CaseIterable, Identifiable {
    case a = "A"
    case b = "B"
    case c = "C"
    case d = "D"
    case e = "E"
    case f = "F"
    case g = "G"
    case h = "H"
    case i = "I"
    case j = "J"
    case k = "K"
    case l = "L"
    case m = "M"
    case n = "N"
    case o = "O"
    case p = "P"
    case q = "Q"
    case r = "R"
    case s = "S"
    case t = "T"
    case u = "U"
    case v = "V"
    case w = "W"
    case x = "X"
    case y = "Y"
    case z = "Z"

    var id: String { rawValue }
    var name: String { rawValue }

    var referenceImageName: String { "isl_letter_" + rawValue.lowercased() }

    /// Cues for the positions shown in the bundled ISLRTC alphabet references.
    var instruction: String {
        switch self {
        case .a:
            "Make two fists with palms facing forward. Curve both thumbs toward each other until the tips meet."
        case .b:
            "Make a small loop with the index finger and thumb of each hand. Bring the two loops together in front of you."
        case .c:
            "Curve the fingers and thumb of one hand into an open C, with the opening visible from the side."
        case .d:
            "Point one index finger up. Curve the other hand against it to make the rounded side of a D."
        case .e:
            "Raise one index finger at an angle. Touch its tip with the other index finger so they meet like a roof."
        case .f:
            "Hold the index and middle fingers of each hand together and cross one pair over the other."
        case .g:
            "Make two fists and stack one on top of the other."
        case .h:
            "Open both hands and lay the fingers of one hand diagonally across the open palm of the other."
        case .i:
            "Point one index finger toward your cheek beside your nose, as shown. Keep the other fingers curled."
        case .j:
            "Make an L with one thumb and index finger. Bring the other index finger across the extended index finger as shown."
        case .k:
            "Raise one index finger vertically. Angle the other index finger against its side and bend that hand's thumb below the contact."
        case .l:
            "Raise your index finger and extend your thumb sideways. Curl the other three fingers to make an L."
        case .m:
            "Show one open palm. Lay the index, middle, and ring fingers of the other hand across its center."
        case .n:
            "Show one open palm. Lay the index and middle fingers of the other hand across its center."
        case .o:
            "Curve one hand and bring your fingertips toward the thumb until they close into a round O."
        case .p:
            "Raise one index finger vertically. Form a loop with the other index finger and thumb and set it against the raised fingertip."
        case .q:
            "Curve one hand into an open C. Bring the opposite index fingertip up to the lower part of the curved hand."
        case .r:
            "Show one open palm. Bend the other index finger and place the hook against the open hand."
        case .s:
            "Make two loose fists, one above the other, and hook their little fingers together."
        case .t:
            "Raise one index finger vertically and rest the other index finger across its tip to make a T."
        case .u:
            "Raise the index finger and thumb of one hand, leaving a gap between them. Curl the remaining three fingers."
        case .v:
            "Facing your palm forward, raise and separate your index and middle fingers. Fold the other fingers under your thumb."
        case .w:
            "Bring both hands together with the fingers angled up and interlace them as shown."
        case .x:
            "Extend both index fingers and cross them diagonally to make an X. Curl the other fingers."
        case .y:
            "Spread the thumb and index finger of one hand. Bring the other index finger across the base of that opening."
        case .z:
            "Hold one hand upright, edge facing forward. Aim the other hand's index finger horizontally into the upright hand."
        }
    }
}
