import Combine
import Foundation

struct ISLPracticeConfirmation {
    let character: PracticeCharacter
    let attemptID: UUID
}

struct PracticeProgressRecord: Codable {
    var count: Int
    var lastPracticed: Date
    var lastAttemptID: UUID
}

final class PracticeProgressStore: ObservableObject {
    static let shared = PracticeProgressStore()

    private let defaults: UserDefaults
    private let key = "signbridge_confirmed_isl_practice_v1"

    @Published private(set) var records: [String: PracticeProgressRecord]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        records = defaults.data(forKey: key).flatMap {
            try? JSONDecoder().decode([String: PracticeProgressRecord].self, from: $0)
        } ?? [:]
    }

    var total: Int { records.values.reduce(0) { $0 + $1.count } }

    func record(for character: PracticeCharacter) -> PracticeProgressRecord? {
        records[character.practiceProgressKey]
    }

    @discardableResult
    func record(_ confirmation: ISLPracticeConfirmation, on date: Date = Date()) -> Bool {
        let character = confirmation.character
        guard ISLHandPoseMatcher.supports(character) else { return false }
        let entry = character.practiceProgressKey
        let previous = records[entry]
        guard previous?.lastAttemptID != confirmation.attemptID else { return false }

        var updated = records
        updated[entry] = PracticeProgressRecord(
            count: (previous?.count ?? 0) + 1,
            lastPracticed: date,
            lastAttemptID: confirmation.attemptID
        )
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        defaults.set(data, forKey: key)
        records = updated
        return true
    }
}
