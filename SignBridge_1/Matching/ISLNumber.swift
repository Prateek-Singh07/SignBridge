/// One-hand numeral forms pictured in the ISLRTC Numbers in ISL chart.
enum ISLNumber: Int, CaseIterable {
    case one = 1, two, three, four, five, six, seven, eight, nine

    var referenceImageName: String { "isl_number_\(rawValue)" }

    var instruction: String {
        switch self {
        case .one:
            "Face your palm forward. Point your index finger up and fold your other fingers under your thumb."
        case .two:
            "Face your palm forward. Raise and separate your index and middle fingers. Fold your ring and little fingers under your thumb."
        case .three:
            "Face your palm forward. Raise your index, middle, and ring fingers. Hold your little finger down with your thumb."
        case .four:
            "Face your palm forward. Spread and raise all four fingers while folding your thumb across your palm."
        case .five:
            "Face your palm forward. Open your hand and spread all four fingers and your thumb."
        case .six:
            "Face your palm forward. Raise only your little finger and curl the other three fingers toward your palm. Rest your thumb across the curled fingers."
        case .seven:
            "Hold your palm forward and raise your index finger with its tip bent over like a hook. Curl your other fingers and rest your thumb against them."
        case .eight:
            "Face your palm forward. Raise and separate your index and middle fingers, extend your thumb out to the side, and curl your ring and little fingers."
        case .nine:
            "Turn your hand sideways with the fingers pointing across and your thumb down. Bend your index finger around the other curled fingers, keeping your thumb separate."
        }
    }
}
