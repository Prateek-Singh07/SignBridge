enum PracticeCategory: String, CaseIterable, Identifiable {
    case uppercase = "Uppercase Alphabet"
    case lowercase = "Lowercase Alphabet"
    case numbers = "Numbers"

    var id: Self { self }

    var range: String {
        switch self {
        case .uppercase: "A–Z"
        case .lowercase: "a–z"
        case .numbers: "1–9"
        }
    }

    var characters: [PracticeCharacter] {
        switch self {
        case .uppercase: ISLLetter.allCases.map(PracticeCharacter.uppercase)
        case .lowercase: ISLLetter.allCases.map(PracticeCharacter.lowercase)
        case .numbers: ISLNumber.allCases.map(PracticeCharacter.number)
        }
    }
}

enum PracticeCharacter: Hashable, Identifiable {
    case uppercase(ISLLetter)
    case lowercase(ISLLetter)
    case number(ISLNumber)

    var id: Self { self }

    var category: PracticeCategory {
        switch self {
        case .uppercase: .uppercase
        case .lowercase: .lowercase
        case .number: .numbers
        }
    }

    var name: String {
        switch self {
        case .uppercase(let letter): letter.name
        case .lowercase(let letter): letter.name.lowercased()
        case .number(let number): String(number.rawValue)
        }
    }

    var title: String {
        category == .numbers ? "Number \(name)" : "Letter \(name)"
    }

    var accessibilityName: String {
        switch self {
        case .uppercase: "Uppercase \(name)"
        case .lowercase: "Lowercase \(name)"
        case .number: title
        }
    }

    var alphabetLetter: ISLLetter? {
        switch self {
        case .uppercase(let letter), .lowercase(let letter): letter
        case .number: nil
        }
    }

    // Existing ASL matching and saved progress belong to the original A–Z flow.
    var legacyLetter: ISLLetter? {
        if case .uppercase(let letter) = self { return letter }
        return nil
    }

    var practiceProgressKey: String {
        switch self {
        case .uppercase(let letter): "uppercase.\(letter.name)"
        case .lowercase(let letter): "lowercase.\(letter.name)"
        case .number(let number): "number.\(number.rawValue)"
        }
    }

    var referenceImageName: String {
        switch self {
        case .uppercase(let letter), .lowercase(let letter): letter.referenceImageName
        case .number(let number): number.referenceImageName
        }
    }

    var instruction: String {
        switch self {
        case .uppercase(let letter), .lowercase(let letter): letter.instruction
        case .number(let number): number.instruction
        }
    }

    func neighbor(at offset: Int) -> Self? {
        let characters = category.characters
        guard let index = characters.firstIndex(of: self) else { return nil }
        let neighbor = index + offset
        return characters.indices.contains(neighbor) ? characters[neighbor] : nil
    }
}
