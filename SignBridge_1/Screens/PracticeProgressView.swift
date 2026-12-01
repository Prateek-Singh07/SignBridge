import SwiftUI

struct PracticeProgressView: View {
    @ObservedObject var progress: PracticeProgressStore
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Practice Progress")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            if progress.total == 0 {
                Text("No confirmed ISL practice yet. Hold a supported sign steady until Live Recognition shows Correct.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(PracticeCategory.allCases) { category in
                            let entries = category.characters.filter { progress.record(for: $0) != nil }
                            if !entries.isEmpty {
                                Text(category.rawValue)
                                    .font(.headline)
                                    .accessibilityAddTraits(.isHeader)

                                ForEach(entries) { character in
                                    if let record = progress.record(for: character) {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(character.title)
                                                    .font(.subheadline.weight(.semibold))
                                                Text(record.lastPracticed, format: .dateTime.day().month().year())
                                                    .font(.caption)
                                                    .foregroundStyle(Theme.secondaryText)
                                            }
                                            Spacer()
                                            Text(record.count.formatted())
                                                .monospacedDigit()
                                                .accessibilityLabel("\(record.count) confirmed practices")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 320)
            }

            Button("Done", action: dismiss)
                .buttonStyle(WarmPrimaryButtonStyle())
        }
        .padding(20)
        .frame(maxWidth: 440)
        .warmCard()
        .contentShape(Rectangle())
        .padding(.horizontal, 20)
    }
}
