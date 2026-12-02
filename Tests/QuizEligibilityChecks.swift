import Foundation

@main enum QuizEligibilityChecks {
    static func main() {
        for count in [0, 5, 10, 15] {
            for _ in 0..<25 {
                let questions = QuizGenerator.generateQuestions(count: count)
                precondition(questions.count == count)
                precondition(Set(questions.map(\.targetLetter)).count == count)
                precondition(questions.allSatisfy { ISLHandPoseMatcher.supports(.uppercase($0.targetLetter)) })
            }
        }
        print("Passed quiz counts, no repeated letters, and exclusion of unsupported recognition targets.")
    }
}
