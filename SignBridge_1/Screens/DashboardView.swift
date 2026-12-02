//
//  DashboardView.swift
//  SignBridge_1
//
//  Created by KIET2 on 24/10/26.
//

import SwiftUI

/// Warm, minimal home dashboard separating Practice Mode and Quiz Mode,
/// featuring a soft cream dropdown menu for Settings, Daily Streak, and Alphabet Mastery popups.
struct DashboardView: View {
    enum CenteredPopupType: Identifiable {
        case settings
        case streak
        case challenge
        case mastery
        case history
        case practiceProgress

        var id: Self { self }
    }

    @ObservedObject private var historyManager = QuizHistoryManager.shared
    @ObservedObject private var practiceProgress = PracticeProgressStore.shared
    @ObservedObject private var masteryManager = LetterMasteryManager.shared
    @ObservedObject private var streakManager = DailyStreakManager.shared
    @ObservedObject private var challengeManager = DailyChallengeManager.shared
    @ObservedObject private var settings = AppSettings.shared

    @State private var isQuizActive = false
    @State private var showDropdownMenu = false
    @State private var activeCenteredPopup: CenteredPopupType? = nil
    @State private var activePracticeLetter: ISLLetter? = nil
    @State private var isLaunchingFromChallenge = false

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    LearningHeading(title: "SignBridge", detail: "Learn Indian Sign Language")

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 268), spacing: 14)], spacing: 14) {
                        NavigationLink {
                            PracticeCategorySelectionView()
                        } label: {
                            DashboardCard(
                                title: "Practice",
                                detail: "Learn letters and numbers with live hand tracking.",
                                action: "Choose a category",
                                icon: "hand.raised.fill",
                                isPrimary: true
                            )
                        }
                        .buttonStyle(WarmCardButtonStyle())
                        .accessibilityLabel("Practice")

                        Button {
                            FeedbackService.shared.playTap()
                            isQuizActive = true
                        } label: {
                            DashboardCard(
                                title: "Quiz",
                                detail: "Test your Indian Sign Language knowledge.",
                                action: "Set up a quiz",
                                icon: "checkmark.bubble",
                                isPrimary: false
                            )
                        }
                        .buttonStyle(WarmCardButtonStyle())
                        .accessibilityLabel("Quiz")
                    }

                    progressSection
                }
                .learningPage(maxWidth: 860)
            }
            .navigationDestination(isPresented: $isQuizActive) {
                QuizSetupView(isQuizActive: $isQuizActive)
            }
            .warmBackground()
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Top-right Menu Button (Soft peach circle with terracotta icon)
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        FeedbackService.shared.playTap()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showDropdownMenu.toggle()
                        }
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: settings.scaled(21), weight: .medium))
                            .foregroundStyle(Theme.terracotta)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Account menu")
                }
            }
            .navigationDestination(item: $activePracticeLetter) { letter in
                LetterPracticeView(letter: letter, legacyChallenge: isLaunchingFromChallenge)
            }
            .onChange(of: activePracticeLetter) { oldVal, newVal in
                if oldVal != nil && newVal == nil && isLaunchingFromChallenge {
                    isLaunchingFromChallenge = false
                    withAnimation(.easeInOut(duration: 0.2)) {
                        activeCenteredPopup = .challenge
                    }
                }
            }

            // Dropdown Menu (Warm cream card anchored below navigation bar)
            if showDropdownMenu {
                ZStack(alignment: .topTrailing) {
                    // Tap-away backdrop with gentle warm brown dimming
                    Theme.backdrop
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showDropdownMenu = false
                            }
                        }

                    VStack {
                        opaqueDropdownMenu
                            .padding(.top, 8)
                            .padding(.trailing, 16)
                        Spacer()
                    }
                    .transition(.scale(scale: 0.95, anchor: .topTrailing).combined(with: .opacity))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .zIndex(99)
            }

            // Dimmed Modal Overlay: Centered Popups (Warm brown backdrop, not black)
            if let popup = activeCenteredPopup {
                ZStack {
                    Theme.backdrop
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                activeCenteredPopup = nil
                            }
                        }

                    switch popup {
                    case .practiceProgress:
                        PracticeProgressView(progress: practiceProgress) {
                            activeCenteredPopup = nil
                        }

                    case .settings:
                        SettingsPopupView(isPresented: Binding(
                            get: { activeCenteredPopup == .settings },
                            set: { if !$0 { activeCenteredPopup = nil } }
                        ))
                        .transition(.scale(scale: 0.95).combined(with: .opacity))

                    case .streak:
                        DailyStreakView(isPresented: Binding(
                            get: { activeCenteredPopup == .streak },
                            set: { if !$0 { activeCenteredPopup = nil } }
                        ))
                        .transition(.scale(scale: 0.95).combined(with: .opacity))

                    case .challenge:
                        DailyChallengePopupView(
                            isPresented: Binding(
                                get: { activeCenteredPopup == .challenge },
                                set: { if !$0 { activeCenteredPopup = nil } }
                            ),
                            onPracticeLetter: { letter in
                                activeCenteredPopup = nil
                                isLaunchingFromChallenge = true
                                activePracticeLetter = letter
                            }
                        )
                        .transition(.scale(scale: 0.95).combined(with: .opacity))

                    case .mastery:
                        AlphabetMasteryPopupView(
                            isPresented: Binding(
                                get: { activeCenteredPopup == .mastery },
                                set: { if !$0 { activeCenteredPopup = nil } }
                            ),
                            onSelectLetter: { letter in
                                activeCenteredPopup = nil
                                activePracticeLetter = letter
                            }
                        )
                        .transition(.scale(scale: 0.95).combined(with: .opacity))

                    case .history:
                        QuizHistoryPopupView(isPresented: Binding(
                            get: { activeCenteredPopup == .history },
                            set: { if !$0 { activeCenteredPopup = nil } }
                        ))
                        .transition(.scale(scale: 0.95).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .ignoresSafeArea()
                .transition(.opacity)
                .zIndex(100)
            }
        }

    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your Progress")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.primaryText)
                .accessibilityAddTraits(.isHeader)

            let challenge = challengeManager.currentChallenge
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
                DropdownMenuItem(
                    iconName: "hand.raised", iconColor: Theme.terracotta,
                    title: "Practice Progress",
                    subtitle: practiceProgress.total == 0
                        ? "No confirmed ISL practice yet"
                        : "\(practiceProgress.total.formatted()) confirmed"
                ) { openCenteredPopup(.practiceProgress) }
                .warmCard(radius: 16)

                DropdownMenuItem(
                    iconName: "target", iconColor: Theme.terracotta,
                    title: "Daily Sign Challenge",
                    subtitle: "\(challenge.progressCount) of \(challenge.totalCount) completed"
                ) { openCenteredPopup(.challenge) }
                .warmCard(radius: 16)

                DropdownMenuItem(
                    iconName: "flame", iconColor: Theme.terracotta,
                    title: "Daily Streak",
                    subtitle: streakManager.currentStreak.formatted() + (streakManager.currentStreak == 1 ? " day" : " days")
                ) { openCenteredPopup(.streak) }
                .warmCard(radius: 16)

                DropdownMenuItem(
                    iconName: "checkmark.seal", iconColor: Theme.sage,
                    title: "Alphabet Mastery",
                    subtitle: "\(masteryManager.masteredCount) of \(masteryManager.totalLetters) mastered"
                ) { openCenteredPopup(.mastery) }
                .warmCard(radius: 16)

                DropdownMenuItem(
                    iconName: "chart.bar.xaxis", iconColor: Theme.terracotta,
                    title: "Quiz History",
                    subtitle: historyManager.totalQuizzes == 0
                        ? "No attempts yet"
                        : "\(historyManager.totalQuizzes) " + (historyManager.totalQuizzes == 1 ? "attempt" : "attempts")
                ) { openCenteredPopup(.history) }
                .warmCard(radius: 16)
            }
        }
    }

    // MARK: - Warm Dropdown Menu

    private var opaqueDropdownMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Option 1: Settings
            DropdownMenuItem(
                iconName: "gearshape.fill",
                iconColor: Theme.terracotta,
                title: "Settings",
                subtitle: "Theme, text size & sound"
            ) {
                openCenteredPopup(.settings)
            }

            Divider()
                .background(Theme.border)
                .padding(.horizontal, 10)

            DropdownMenuItem(
                iconName: "rectangle.portrait.and.arrow.right",
                iconColor: Theme.rose,
                title: "Log Out",
                subtitle: "Sign out of account"
            ) {
                FeedbackService.shared.playTap()
                withAnimation(.easeInOut(duration: 0.15)) {
                    showDropdownMenu = false
                }
                CameraSessionManager.shared.stop()
                AuthManager.shared.logout()
            }
        }
        .padding(.vertical, 6)
        .frame(width: 250)
        .background(Theme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .shadow(color: Theme.terracotta.opacity(0.12), radius: 18, x: 0, y: 8)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture { /* Consume taps inside menu */ }
    }

    private func openCenteredPopup(_ popup: CenteredPopupType) {
        FeedbackService.shared.playTap()
        withAnimation(.easeInOut(duration: 0.15)) {
            showDropdownMenu = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.easeInOut(duration: 0.2)) {
                activeCenteredPopup = popup
            }
        }
    }
}

// MARK: - Dropdown Menu Item Row

private struct DropdownMenuItem: View {
    let iconName: String
    let iconColor: Color
    let title: String
    let subtitle: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(iconColor.opacity(0.14))
                        .frame(width: 32, height: 32)

                    Image(systemName: iconName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(iconColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primaryText)

                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.secondaryText.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isHovered ? iconColor.opacity(0.08) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct DashboardCard: View {
    let title: String
    let detail: String
    let action: String
    let icon: String
    let isPrimary: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(isPrimary ? Color.white : Theme.terracotta)
                .frame(width: 42, height: 42)
                .background(isPrimary ? Theme.terracotta : Theme.fieldSurface, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)

            Text(title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.primaryText)

            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            HStack {
                Text(action)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Theme.terracotta)
            .padding(.top, 4)
        }
        .multilineTextAlignment(.leading)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .warmCard()
        .overlay {
            if isPrimary {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(Theme.terracotta.opacity(0.42), lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

#Preview {
    NavigationStack {
        DashboardView()
    }
}
