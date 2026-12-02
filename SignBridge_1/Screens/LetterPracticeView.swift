//
//  LetterPracticeView.swift
//  SignBridge_1
//
//  Created by KIET2 on 23/10/26.
//

import AVFoundation
import SwiftUI
import UIKit

/// Shared practice screen for letters and numbers with live hand tracking.
struct LetterPracticeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject private var cameraManager = CameraSessionManager.shared
    @StateObject private var poseProcessor = HandPoseProcessor()

    @State private var currentCharacter: PracticeCharacter
    private let isLegacyChallenge: Bool

    // State machine for "Held pose triggers ONCE" & "Require hand to leave or letter change"
    @State private var hasRecordedPracticeMatch = false
    @State private var hasHandLeftAfterMatch = true
    @State private var attemptID = UUID()
    @ObservedObject private var practiceProgress = PracticeProgressStore.shared

    // Contextual similar-letter comparison modal
    @State private var activeComparison: SimilarLetterComparison? = nil

    // Alphabet Explorer modal
    @State private var showCharacterExplorer = false
    #if DEBUG
    @State private var landmarkCapture: LandmarkCapture?
    @State private var captureMessage: String?
    #endif

    init(letter: ISLLetter, legacyChallenge: Bool = false) {
        self.init(character: .uppercase(letter), legacyChallenge: legacyChallenge)
    }

    init(character: PracticeCharacter, legacyChallenge: Bool = false) {
        _currentCharacter = State(initialValue: character)
        isLegacyChallenge = legacyChallenge
    }

    private var feedback: ISLPracticeFeedback {
        if isLegacyChallenge {
            guard !poseProcessor.detectedHands.isEmpty else { return .noHand }
            let result = poseProcessor.matchResult
            if result.isMatched { return .correct }
            if let hint = result.hint { return .incorrect(hint) }
            return .evaluating
        }
        if !ISLHandPoseMatcher.supports(currentCharacter) { return .unsupported }
        return poseProcessor.practiceFeedback
    }

    private var isTargetMatched: Bool { feedback == .correct }

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                let isWide = geometry.size.width >= 720

                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        characterNavigationView
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .frame(maxWidth: 580)
                            .frame(maxWidth: .infinity)
                        Divider().overlay(Theme.border)
                    }
                    .background(Theme.cardSurface)
                    .zIndex(1)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            headerBar

                            if isWide {
                                HStack(alignment: .top, spacing: 18) {
                                    VStack(spacing: 14) {
                                        referenceCard
                                    }
                                    .frame(width: min((geometry.size.width - 58) * 0.43, 422))

                                    VStack(spacing: 12) {
                                        cameraSection(aspectRatio: 4.0 / 3.0)
                                        liveRecognitionCard
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            } else {
                                VStack(spacing: 14) {
                                    referenceCard
                                    cameraSection(aspectRatio: 3.0 / 4.0)
                                    liveRecognitionCard
                                }
                            }
                        }
                        .learningPage(maxWidth: isWide ? 1040 : 580)
                    }
                }
            }
            .warmBackground()
            .navigationTitle("Practice")
            .navigationBarTitleDisplayMode(.inline)

            // Dimmed Modal Overlay: Similar-Letter Comparison Popup
            if let comparison = activeComparison {
                ZStack {
                    Theme.backdrop
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            FeedbackService.shared.playTap()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                activeComparison = nil
                            }
                        }

                    SimilarLetterComparisonPopupView(
                        comparison: comparison,
                        usesLowercase: currentCharacter.category == .lowercase,
                        onDismiss: {
                            FeedbackService.shared.playTap()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                activeComparison = nil
                            }
                        }
                    )
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .zIndex(100)
            }

            // Dimmed Modal Overlay: Alphabet Explorer Popup
            if showCharacterExplorer {
                ZStack {
                    Theme.backdrop
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            FeedbackService.shared.playTap()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showCharacterExplorer = false
                            }
                        }

                    AlphabetExplorerPopupView(
                        isPresented: $showCharacterExplorer,
                        currentCharacter: currentCharacter,
                        onSelectCharacter: { character in
                            navigateToCharacter(character)
                        }
                    )
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .zIndex(105)
            }
        }
        #if DEBUG
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if ProcessInfo.processInfo.arguments.contains("--practice-debug-footer"), HandPoseProcessor.showsPracticeDiagnostic, !isLegacyChallenge {
                recognitionDiagnostic
            }
        }
        .onReceive(poseProcessor.$practiceDiagnostic) { frame in
            updateLandmarkCapture(frame)
        }
        #endif
        .onAppear {
            startPractice(for: currentCharacter)
        }
        .onDisappear {
            cameraManager.stop()
            poseProcessor.resetMatch()
        }
        .onChange(of: isTargetMatched) { _, matched in
            if matched, isLegacyChallenge { recordPracticeMatch() }
        }
        .onReceive(poseProcessor.$detectedHands) { hands in
            if hands.isEmpty { hasHandLeftAfterMatch = true }
        }
        .onReceive(poseProcessor.practiceConfirmations) { confirmation in
            guard !isLegacyChallenge, confirmation.character == currentCharacter,
                  confirmation.attemptID == attemptID else { return }
            recordPracticeMatch(confirmation)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                cameraManager.start()
            } else {
                cameraManager.pause()
                poseProcessor.resetMatch()
            }
        }
    }

    #if DEBUG
    private var recognitionDiagnostic: some View {
        let frame = poseProcessor.practiceDiagnostic.flatMap {
            $0.character == currentCharacter && $0.attemptID == attemptID ? $0 : nil
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(currentCharacter.category.rawValue) · \(currentCharacter.practiceProgressKey) · \(frame?.matcher ?? "Waiting for camera frame")")
            if let frame {
                Text("Frame \(frame.frameNumber) · Vision hands \(frame.observations) · Readable \(frame.readableHands) · UI received")
                Text("Matcher \(String(describing: frame.result.assessment)) · Hold \(frame.result.acceptedFrames)/\(ISLFeedbackStabilizer.requiredFrames) · UI \(String(describing: feedback))")
                if let score = frame.result.score {
                    Text("Geometry score \(score, format: .number.precision(.fractionLength(2)))")
                }
                if let evidence = frame.overlapEvidence { Text(evidence) }
                HStack {
                    Button(landmarkCapture == nil ? "Copy next 2 seconds of landmarks" : "Cancel capture") {
                        if landmarkCapture == nil {
                            landmarkCapture = LandmarkCapture(characterID: currentCharacter.practiceProgressKey,
                                                              startedAt: frame.timestamp)
                            captureMessage = "Capturing normalized hand landmarks…"
                        } else {
                            landmarkCapture = nil
                            captureMessage = "Capture canceled"
                        }
                    }
                    if let captureMessage { Text(captureMessage) }
                }
            }
        }
        .font(.caption2.monospaced())
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.regularMaterial)
    }

    private struct LandmarkCapture: Encodable {
        struct Frame: Encodable {
            let elapsedSeconds: TimeInterval
            let size: CGSize
            let hands: [Int: [String: [Double]]]
        }
        let characterID: String
        let startedAt: TimeInterval
        var frames: [Frame] = []
    }

    private func updateLandmarkCapture(_ diagnostic: HandPoseProcessor.PracticeDiagnostic?) {
        guard var capture = landmarkCapture else { return }
        guard let diagnostic, diagnostic.character == currentCharacter, diagnostic.attemptID == attemptID,
              capture.characterID == currentCharacter.practiceProgressKey else {
            landmarkCapture = nil
            captureMessage = "Capture canceled"
            return
        }
        let elapsed = diagnostic.timestamp - capture.startedAt
        capture.frames.append(.init(elapsedSeconds: elapsed, size: diagnostic.frameSize, hands:
            Dictionary(uniqueKeysWithValues: poseProcessor.detectedHands.map { hand in
                (hand.id, hand.landmarks.mapValues { [Double($0.point.x), Double($0.point.y), Double($0.confidence)] })
            })))
        if elapsed < 2, capture.frames.count < 120 {
            landmarkCapture = capture
            return
        }
        landmarkCapture = nil
        guard let data = try? JSONEncoder().encode(capture), let json = String(data: data, encoding: .utf8) else {
            captureMessage = "Could not encode landmarks"
            return
        }
        UIPasteboard.general.setItems([["public.utf8-plain-text": json]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        captureMessage = "Copied \(capture.frames.count) landmark frames locally"
    }
    #endif

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(currentCharacter.category.rawValue)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.secondaryText)

            Text(currentCharacter.title)
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(Theme.primaryText)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 1. Live Hand Tracking Camera Section

    @ViewBuilder
    private func cameraSection(aspectRatio: CGFloat) -> some View {
        VStack(spacing: 10) {
            switch cameraManager.permissionState {
            case .running:
                VStack(spacing: 10) {
                    // Top row: Tracking status chip
                    HStack {
                        // Feature 1: Status chip: "Hand Detected" / "No Hand Detected" (icon + text)
                        HStack(spacing: 6) {
                            let count = poseProcessor.detectedHands.count
                            let iconName = count >= 2 ? "hands.sparkles.fill" : (count == 1 ? "hand.raised.fill" : "hand.wave")
                            let statusText = count >= 2 ? "2 Hands Detected" : (count == 1 ? "Hand Detected" : "No Hand Detected")
                            let statusColor = count > 0 ? Theme.sage : Theme.secondaryText
                            let textColor = count > 0 ? Theme.primaryText : Theme.secondaryText

                            Image(systemName: iconName)
                                .font(.caption)
                                .foregroundStyle(statusColor)

                            Text(statusText)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(textColor)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Theme.cardSurface)
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                        .shadow(color: Theme.shadowColor, radius: 8, x: 0, y: 3)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(poseProcessor.detectedHands.count >= 2 ? "Status: 2 Hands Detected" : (poseProcessor.detectedHands.isEmpty ? "Status: No Hand Detected" : "Status: Hand Detected"))

                        Spacer()
                    }

                    // Size the viewport before attaching the UIKit preview. This keeps preview
                    // layout invalidations out of SwiftUI's aspect-ratio measurement.
                    Color.clear
                        .aspectRatio(aspectRatio, contentMode: .fit)
                        .overlay {
                            CameraPreviewView(
                                session: cameraManager.session,
                                presentation: cameraManager.presentation
                            )
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                        .overlay {
                            HandSkeletonView(
                                hands: poseProcessor.detectedHands,
                                videoDimensions: poseProcessor.videoDimensions
                            )
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(cameraBorderColor, lineWidth: 2.5)
                        )
                        .shadow(color: Theme.shadowColor, radius: Theme.shadowRadius, x: 0, y: Theme.shadowY)
                }

            case .notDetermined:
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Starting camera...")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(height: 260)
                .frame(maxWidth: .infinity)
                .background(Theme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))

            case .denied, .restricted:
                VStack(spacing: 14) {
                    Text("Camera Access Required")
                        .font(.headline)
                        .foregroundStyle(Theme.primaryText)

                    Text("SignBridge uses the camera to track hand gestures in real time. Please enable camera access in Settings.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)

                    Button("Open Settings") {
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(settingsURL)
                        }
                    }
                    .buttonStyle(WarmPrimaryButtonStyle(backgroundColor: Theme.terracotta))
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(Theme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))

            case .unavailable(let reason):
                VStack(spacing: 12) {
                    Text("Camera Unavailable")
                        .font(.headline)
                        .foregroundStyle(Theme.primaryText)
                    Text(reason)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(Theme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            }
        }
    }

    // MARK: - 2. Live Recognition Card

    private var liveRecognitionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Live Recognition")
                    .font(.headline)
                    .foregroundStyle(Theme.primaryText)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    FeedbackService.shared.playTap()
                    retryPractice()
                } label: {
                    Label("Retry", systemImage: "arrow.counterclockwise")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
                .tint(Theme.terracotta)
                .accessibilityLabel("Restart recognition for \(currentCharacter.accessibilityName)")
            }

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: liveRecognitionStateIcon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(liveRecognitionStateColor)
                    .frame(width: 40, height: 40)
                    .background(liveRecognitionStateColor.opacity(0.13), in: .rect(cornerRadius: 11))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(recognitionHeadline)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primaryText)

                    Text(recognitionDetail)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(liveRecognitionStateColor.opacity(0.08), in: .rect(cornerRadius: 13))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .warmCard()
    }

    private var characterNavigationView: some View {
        HStack(spacing: 8) {
            Button {
                FeedbackService.shared.playTap()
                goToPreviousCharacter()
            } label: {
                Label(previousCharacter.map { "Previous · \($0.name)" } ?? "Previous", systemImage: "chevron.left")
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .buttonStyle(WarmSecondaryButtonStyle(tintColor: Theme.primaryText))
            .disabled(previousCharacter == nil)
            .accessibilityLabel(previousCharacter.map { "Previous character, \($0.accessibilityName)" } ?? "Previous character")

            Button {
                FeedbackService.shared.playTap()
                withAnimation(.easeInOut(duration: 0.2)) {
                    showCharacterExplorer = true
                }
            } label: {
                Label(currentCharacter.category == .numbers ? "Numbers" : "Alphabet", systemImage: "square.grid.3x3")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(WarmSecondaryButtonStyle())
            .accessibilityLabel(currentCharacter.category == .numbers ? "Open number navigator" : "Open alphabet navigator")

            Button {
                FeedbackService.shared.playTap()
                advanceToNextCharacter()
            } label: {
                HStack(spacing: 6) {
                    Text(nextCharacter.map { "Next · \($0.name)" } ?? "Next")
                    Image(systemName: "chevron.right")
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
            .buttonStyle(WarmPrimaryButtonStyle())
            .disabled(nextCharacter == nil)
            .accessibilityLabel(nextCharacter.map { "Next character, \($0.accessibilityName)" } ?? "Next character")
        }
    }

    // MARK: - Reference Card (Target Letter & Reference Image)

    private var referenceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Target Sign", systemImage: "hand.raised")
                .font(.headline)
                .foregroundStyle(Theme.primaryText)
                .accessibilityAddTraits(.isHeader)

            // Reference Image
            referenceImageView

            // Practice Instructions
            Text(currentCharacter.instruction)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            // Contextual Similar-Letter Comparison Note
            if let letter = currentCharacter.alphabetLetter,
               let comparison = SimilarLetterComparison.comparison(for: letter) {
                Button {
                    FeedbackService.shared.playTap()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        activeComparison = comparison
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.left.and.right.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.terracotta)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text("Similar Sign:")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.primaryText)

                                Text("Letter " + comparisonName(for: comparison.comparedLetter))
                                    .font(.system(size: 11, weight: .black, design: .rounded))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Theme.terracotta.opacity(0.14))
                                    .foregroundStyle(Theme.terracotta)
                                    .clipShape(Capsule())
                            }

                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(Theme.terracotta.opacity(0.8))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Theme.fieldSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("These letters can be easy to confuse. Tap to compare letter " + currentCharacter.name + " with letter " + comparisonName(for: comparison.comparedLetter))
            }
        }
        .padding(18)
        .warmCard()
    }

    // MARK: - Reference Image

    @ViewBuilder
    private var referenceImageView: some View {
        let imageName = currentCharacter.referenceImageName
        if UIImage(named: imageName) != nil {
            HStack {
                Spacer()
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 196)
                    .accessibilityLabel("ISL reference for \(currentCharacter.accessibilityName)")
                Spacer()
            }
            .padding(.vertical, 8)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
        } else {
            HStack {
                Spacer()
                Text("Reference image not available")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
            }
            .padding(.vertical, 14)
            .background(Theme.fieldSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: - State Logic & Pipeline Processing

    private func startPractice(for target: PracticeCharacter) {
        configureRecognition(for: target)
        cameraManager.setupAndStart(
            sampleBufferDelegate: poseProcessor,
            queue: poseProcessor.processingQueue
        )
    }

    private func configureRecognition(for target: PracticeCharacter) {
        if isLegacyChallenge, let letter = target.alphabetLetter {
            poseProcessor.setRecognitionTarget(.legacy(letter))
        } else {
            poseProcessor.setRecognitionTarget(.practice(target, attemptID: attemptID))
        }
    }

    private func recordPracticeMatch(_ confirmation: ISLPracticeConfirmation? = nil) {
        guard !hasRecordedPracticeMatch else { return }
        if let confirmation {
            guard practiceProgress.record(confirmation) else { return }
        } else if !hasHandLeftAfterMatch {
            return
        }
        hasRecordedPracticeMatch = true
        hasHandLeftAfterMatch = false

        if let letter = currentCharacter.alphabetLetter {
            LetterMasteryManager.shared.recordPracticeSuccess(for: letter)
            DailyChallengeManager.shared.recordPracticeSuccess(for: letter)
        }
        DailyStreakManager.shared.recordMeaningfulActivity()
        FeedbackService.shared.playSuccess()
    }

    private func navigateToCharacter(_ target: PracticeCharacter) {
        currentCharacter = target
        attemptID = UUID()
        configureRecognition(for: target)
        hasRecordedPracticeMatch = false
        hasHandLeftAfterMatch = true
        activeComparison = nil
    }

    private func advanceToNextCharacter() {
        guard let next = nextCharacter else { return }
        navigateToCharacter(next)
    }

    private func goToPreviousCharacter() {
        guard let prev = previousCharacter else { return }
        navigateToCharacter(prev)
    }

    private func retryPractice() {
        attemptID = UUID()
        configureRecognition(for: currentCharacter)
        hasRecordedPracticeMatch = false
    }

    private var previousCharacter: PracticeCharacter? { currentCharacter.neighbor(at: -1) }

    private var nextCharacter: PracticeCharacter? { currentCharacter.neighbor(at: 1) }

    private func comparisonName(for letter: ISLLetter) -> String {
        currentCharacter.category == .lowercase ? letter.name.lowercased() : letter.name
    }

    private var recognitionHeadline: String {
        if isLegacyChallenge { return isTargetMatched ? "Legacy ASL match" : "Legacy ASL challenge" }
        if isTargetMatched { return "Correct! \(currentCharacter.title) recognized." }
        return liveRecognitionStateText
    }

    private var recognitionDetail: String {
        if isLegacyChallenge {
            if isTargetMatched { return "Counted toward your daily challenge." }
            if case .incorrect(let hint) = feedback { return hint }
            return "Show the letter to the legacy ASL matcher."
        }

        switch feedback {
        case .noHand:
            return "Move your signing hand into the camera frame."
        case .evaluating:
            return "Keep your fingertips and wrist in view."
        case .holdSteady:
            return "Hold the gesture in place for a moment."
        case .incorrect(let hint), .cannotVerify(let hint):
            return hint
        case .correct:
            guard let record = practiceProgress.record(for: currentCharacter) else {
                return "Your hand position matches the reference in the camera view."
            }
            let count = record.count.formatted()
            return record.count == 1 ? "Saved as your first confirmed practice." : "\(count) confirmed practices saved."
        case .unsupported:
            if currentCharacter.alphabetLetter == .s {
                return "Hook the little fingers as pictured. Recognition is pending: the camera cannot yet verify both linked hooks when they overlap."
            }
            if currentCharacter.alphabetLetter == .w {
                return "Interlace the fingers as pictured. Recognition is pending: overlapping open hands alone cannot verify interlacing."
            }
            if currentCharacter.alphabetLetter == .i {
                return "This sign needs a hand-to-face check. Use the reference to practice."
            }
            return "Use the reference and your camera view to practice this sign."
        }
    }

    private var liveRecognitionStateText: String {
        switch feedback {
        case .noHand: "No Hand Detected"
        case .evaluating: "Evaluating"
        case .holdSteady: "Almost there!"
        case .incorrect: "Adjust Gesture"
        case .cannotVerify: "Cannot Verify"
        case .correct: isLegacyChallenge ? "Legacy Match" : "Correct Gesture"
        case .unsupported: "Recognition Pending"
        }
    }

    private var liveRecognitionStateIcon: String {
        switch feedback {
        case .noHand: "hand.wave"
        case .evaluating: "sparkles"
        case .holdSteady: "hand.raised.fill"
        case .incorrect: "exclamationmark.circle"
        case .cannotVerify: "questionmark.circle"
        case .correct: "checkmark.circle.fill"
        case .unsupported: "info.circle"
        }
    }

    private var liveRecognitionStateColor: Color {
        switch feedback {
        case .noHand, .unsupported: Theme.secondaryText
        case .correct: Theme.sage
        case .incorrect: Theme.rose
        case .holdSteady, .cannotVerify: Theme.amber
        case .evaluating: Theme.terracotta
        }
    }

    private var cameraBorderColor: Color {
        switch feedback {
        case .noHand, .unsupported: Theme.border
        case .correct: Theme.sage
        case .incorrect, .cannotVerify, .holdSteady: Theme.amber
        case .evaluating: Theme.peach
        }
    }
}

#Preview {
    NavigationStack {
        LetterPracticeView(letter: .b)
    }
}


// MARK: - Similar-Letter Comparison Model

struct SimilarLetterComparison: Identifiable {
    let id = UUID()
    let targetLetter: ISLLetter
    let comparedLetter: ISLLetter
    let differenceExplanation: String
    let targetKeyPoint: String
    let comparedKeyPoint: String

    static func comparison(for letter: ISLLetter) -> SimilarLetterComparison? {
        let pair: (ISLLetter, ISLLetter)
        let difference: String

        switch letter {
        case .m, .n:
            pair = (.m, .n)
            difference = "Count the fingers resting on the open palm. M uses three and N uses two."
        case .u, .v:
            pair = (.u, .v)
            difference = "Look for the thumb. It stays raised in U and folds across the curled fingers in V."
        case .c, .o:
            pair = (.c, .o)
            difference = "In C, the fingertips leave an opening. In O, they meet the thumb to close it."
        case .d, .p:
            pair = (.d, .p)
            difference = "The curved hand sits against the side of the upright index finger in D and meets its tip in P."
        default:
            return nil
        }

        let other = letter == pair.0 ? pair.1 : pair.0
        return SimilarLetterComparison(
            targetLetter: letter,
            comparedLetter: other,
            differenceExplanation: difference,
            targetKeyPoint: letter.instruction,
            comparedKeyPoint: other.instruction
        )
    }
}

// MARK: - Similar-Letter Comparison Popup View

struct SimilarLetterComparisonPopupView: View {
    let comparison: SimilarLetterComparison
    let usesLowercase: Bool
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.left.and.right.circle.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.terracotta)

                    Text("Compare: " + letterName(comparison.targetLetter) + " vs " + letterName(comparison.comparedLetter))
                        .font(.headline)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.primaryText)
                }

                Spacer()

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Comparison")
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider().background(Theme.border)

            // Content
            ScrollView {
                VStack(spacing: 16) {
                    // Side-by-side ISL reference cards
                    HStack(alignment: .top, spacing: 12) {
                        comparisonLetterCard(
                            letter: comparison.targetLetter,
                            badgeTitle: "Current Target",
                            badgeColor: Theme.terracotta,
                            keyPoint: comparison.targetKeyPoint
                        )

                        comparisonLetterCard(
                            letter: comparison.comparedLetter,
                            badgeTitle: "Similar Sign",
                            badgeColor: Theme.amber,
                            keyPoint: comparison.comparedKeyPoint
                        )
                    }

                    // Key Difference Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Theme.amber)

                            Text("Key Difference")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.primaryText)
                        }

                        Text(comparison.differenceExplanation)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.amber.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.amber.opacity(0.25), lineWidth: 1)
                    )
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }

            Divider().background(Theme.border)

            // Bottom Action
            Button {
                onDismiss()
            } label: {
                Text("Back to Practice")
            }
            .buttonStyle(WarmPrimaryButtonStyle(backgroundColor: Theme.terracotta))
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(maxWidth: 480)
        .background(Theme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .shadow(color: Theme.terracotta.opacity(0.12), radius: 20, x: 0, y: 8)
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .onTapGesture { /* Prevent dismissal when tapping inside the card */ }
        .padding(.horizontal, 20)
    }

    private func letterName(_ letter: ISLLetter) -> String {
        usesLowercase ? letter.name.lowercased() : letter.name
    }

    private func comparisonLetterCard(
        letter: ISLLetter,
        badgeTitle: String,
        badgeColor: Color,
        keyPoint: String
    ) -> some View {
        VStack(spacing: 8) {
            // Letter Badge & Label
            HStack(spacing: 6) {
                Text(letterName(letter))
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(badgeColor)
                    .clipShape(Circle())

                Text(badgeTitle)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(badgeColor)

                Spacer()
            }

            // Image Container
            let imageName = letter.referenceImageName
            if UIImage(named: imageName) != nil {
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 115)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
                    .accessibilityLabel("ISL reference for " + (usesLowercase ? "lowercase " : "uppercase ") + letterName(letter))
            } else {
                Text("No Image")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(height: 115)
                    .frame(maxWidth: .infinity)
                    .background(Theme.fieldSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Finger gesture key point
            Text(keyPoint)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Theme.fieldSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(badgeColor.opacity(0.3), lineWidth: 1)
        )
    }
}
