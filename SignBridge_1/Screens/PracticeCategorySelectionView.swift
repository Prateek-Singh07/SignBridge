import SwiftUI

struct PracticeCategorySelectionView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LearningHeading(title: "Choose a category", detail: "Pick an alphabet or number set.")
                    .padding(.bottom, 8)

                ForEach(PracticeCategory.allCases) { category in
                    NavigationLink {
                        LessonSelectionView(category: category)
                    } label: {
                        HStack(spacing: 14) {
                            Text(category.range)
                                .font(.headline.monospaced())
                                .foregroundStyle(Theme.terracotta)
                                .padding(.horizontal, 10)
                                .frame(minWidth: 62, minHeight: 48)
                                .background(Theme.fieldSurface, in: .rect(cornerRadius: 12))

                            Text(category.rawValue)
                                .font(.headline)
                                .foregroundStyle(Theme.primaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .multilineTextAlignment(.leading)

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                                .accessibilityHidden(true)
                        }
                        .padding(14)
                        .warmCard(radius: 17)
                    }
                    .buttonStyle(WarmCardButtonStyle())
                    .accessibilityLabel(category.rawValue + ", " + category.range)
                }
            }
            .learningPage(maxWidth: 640)
        }
        .warmBackground()
        .navigationTitle("Practice")
        .navigationBarTitleDisplayMode(.inline)
    }
}
