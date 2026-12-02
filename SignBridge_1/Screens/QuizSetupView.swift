//
//  QuizSetupView.swift
//  SignBridge_1
//
//  Created by KIET2 on 24/10/26.
//

import SwiftUI

/// Warm, minimal setup screen for configuring Quiz Mode parameters.
/// Allows learners to pick question count (5, 10, or 15) and review testing guidelines.
struct QuizSetupView: View {
    @Binding var isQuizActive: Bool

    @State private var selectedCount: Int = 10
    @State private var isQuestionActive: Bool = false

    private let presetCounts = [5, 10, 15]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LearningHeading(title: "Set up a quiz", detail: "Recall each letter before revealing its reference.")

                VStack(alignment: .leading, spacing: 12) {
                    Text("Questions")
                        .font(.headline)
                        .foregroundStyle(Theme.primaryText)
                        .accessibilityAddTraits(.isHeader)

                    HStack(spacing: 8) {
                        ForEach(presetCounts, id: \.self) { count in
                            let isSelected = selectedCount == count
                            Button {
                                FeedbackService.shared.playTap()
                                selectedCount = count
                            } label: {
                                Text(count.formatted())
                                    .font(.title3.weight(.semibold).monospacedDigit())
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .foregroundStyle(isSelected ? Color.white : Theme.primaryText)
                                    .background(isSelected ? Theme.terracotta : Theme.fieldSurface, in: .rect(cornerRadius: 12))
                            }
                            .buttonStyle(WarmCardButtonStyle())
                            .accessibilityLabel("\(count) questions")
                            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        }
                    }
                }
                .padding(16)
                .warmCard()

                VStack(alignment: .leading, spacing: 14) {
                    Text("How it works")
                        .font(.headline)
                        .foregroundStyle(Theme.primaryText)
                        .accessibilityAddTraits(.isHeader)

                    guideRow(icon: "camera.viewfinder", color: Theme.terracotta, title: "Capture an answer",
                             detail: "Form the letter in the camera, then tap Capture Answer.")
                    guideRow(icon: "checkmark.seal", color: Theme.sage, title: "ISL practice scoring",
                             detail: "Earn one point per confirmed sign. Hold your gesture before capturing. Only letters with available recognition are included.")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .warmCard()

                // Start Quiz Button (Terracotta)
                Button {
                    FeedbackService.shared.playTap()
                    isQuestionActive = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text("Start Quiz (\(selectedCount) Questions)")
                    }
                }
                .buttonStyle(WarmPrimaryButtonStyle(backgroundColor: Theme.terracotta))
                .padding(.top, 4)
                .navigationDestination(isPresented: $isQuestionActive) {
                    QuizQuestionView(
                        questionCount: selectedCount,
                        onExitToDashboard: {
                            isQuestionActive = false
                            isQuizActive = false
                        }
                    )
                }
            }
            .learningPage(maxWidth: 580)
        }
        .warmBackground()
        .navigationTitle("Quiz Setup")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guideRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 28, height: 28)

                Image(systemName: icon)
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(color)
            }
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primaryText)

                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}
