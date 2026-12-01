//
//  LessonSelectionView.swift
//  SignBridge_1
//
//  Created by KIET2 on 23/10/26.
//

import SwiftUI

/// Character grid with the existing mastery badges for uppercase practice.
struct LessonSelectionView: View {
    let category: PracticeCategory
    let characters: [PracticeCharacter]
    let customTitle: String?
    let customSubtitle: String?

    @ObservedObject private var masteryManager = LetterMasteryManager.shared
    @State private var selectedCharacter: PracticeCharacter?

    init(category: PracticeCategory) {
        self.category = category
        self.characters = category.characters
        self.customTitle = nil
        self.customSubtitle = nil
    }

    init(
        letters: [ISLLetter],
        customTitle: String,
        customSubtitle: String
    ) {
        self.category = .uppercase
        self.characters = letters.map(PracticeCharacter.uppercase)
        self.customTitle = customTitle
        self.customSubtitle = customSubtitle
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LearningHeading(
                    title: customTitle ?? category.rawValue,
                    detail: customSubtitle ?? "Choose a character, then start practice."
                )

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 9)], spacing: 9) {
                    ForEach(characters) { character in
                        characterTile(character)
                    }
                }
            }
            .learningPage()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider().overlay(Theme.border)
                startControl
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            }
            .background(Theme.cardSurface)
        }
        .warmBackground()
        .navigationTitle("Characters")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func characterTile(_ character: PracticeCharacter) -> some View {
        let isSelected = selectedCharacter == character
        let status = character.legacyLetter.map { masteryManager.status(for: $0) }

        return Button {
            FeedbackService.shared.playTap()
            selectedCharacter = character
        } label: {
            Text(character.name)
                .font(.system(size: AppSettings.shared.scaled(30), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Theme.terracotta : Theme.primaryText)
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 66)
                .background(isSelected ? Theme.terracotta.opacity(0.10) : Theme.cardSurface, in: .rect(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(isSelected ? Theme.terracotta : Theme.border, lineWidth: isSelected ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.terracotta)
                            .font(.caption)
                            .padding(6)
                            .accessibilityHidden(true)
                    } else if let status, status != .new {
                        Image(systemName: status.iconName)
                            .foregroundStyle(status.badgeColor)
                            .font(.caption2)
                            .padding(7)
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(WarmCardButtonStyle())
        .accessibilityLabel(status.map { "\(character.accessibilityName), status \($0.rawValue)" } ?? character.accessibilityName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    @ViewBuilder
    private var startControl: some View {
        if let character = selectedCharacter {
            NavigationLink {
                LetterPracticeView(character: character)
            } label: {
                Label("Practice \(character.name)", systemImage: "arrow.right")
            }
            .buttonStyle(WarmPrimaryButtonStyle())
            .accessibilityLabel("Start practice for \(character.accessibilityName)")
        } else {
            Button("Start Practice") {}
                .buttonStyle(WarmPrimaryButtonStyle())
                .disabled(true)
        }
    }
}

#Preview {
    NavigationStack {
        LessonSelectionView(category: .uppercase)
    }
}
