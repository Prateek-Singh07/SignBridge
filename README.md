# SignBridge 🤟

SignBridge is a native SwiftUI app for learning Indian Sign Language (ISL) letters and numbers. It uses Apple Vision to show live hand landmarks alongside bundled references.

## Features

- **Practice Mode & Coach**
  - Choose Uppercase Alphabet (A–Z), Lowercase Alphabet (a–z), or Numbers (1–9) from Practice Mode.
  - Each category uses the existing Target Sign card, Practice Coach, live camera, and character navigation.
  - Both written cases share the ISLRTC letter references. Numbers have original line illustrations based on the ISLRTC chart.
- **Hand Tracking & Legacy Recognition**
  - Apple Vision tracks up to two hands and overlays a skeleton.
  - ISL practice checks the supported letters listed below in both written cases and numerals 1–9. Feedback requires a steady sequence of camera landmarks.
  - Letter I needs a hand-to-face check. Other pending signs remain available for reference-guided practice.
  - Quizzes and the Daily Sign Challenge retain their legacy ASL scoring and existing progress records.

- **Daily Sign Challenge:**
  - Deterministic 5-letter daily challenge that refreshes every midnight.
  - Existing completion tracking uses legacy uppercase matches.
  - Local persistence across app restarts with duplicate protection.
  - Celebration screen upon completing all 5 daily signs with streak recording.

- **Quiz Mode & Performance Analytics:**
  - Answer uppercase prompts with the legacy ASL matcher and review results.
  - Quiz history tracking with score analytics, accuracy percentages, and performance trends over time.

- **Warm, Accessible Design:**
  - Custom warm design system (Terracotta, Peach, Sage, Amber).
  - Dynamic type text scaling, accessibility labels, and haptic/audio feedback chimes.

### ISL matcher checks

Run this from the repository root to check both hand sides, landscape and portrait geometry, incorrect poses, missing landmarks, feedback timing, and confirmed progress across restart.

```sh
xcrun --sdk macosx swiftc SignBridge_1/Matching/{ISLLetter,ISLNumber,PracticeCharacter,PoseMatchResult,ISLHandPoseMatcher,ISLAlphabetPoseMatcher,ISLContextPoseMatcher,ISLFeedbackStabilizer}.swift SignBridge_1/Mastery/PracticeProgressStore.swift Tests/ISLMatchingChecks.swift Tests/ISLFinalLetterChecks.swift -o /tmp/signbridge-isl-checks
/tmp/signbridge-isl-checks
```

The check includes a tolerance matrix for bend, angle, spacing, size, and distance across the supported targets. It also compares each pose to competing gestures. V and number 2 share the same handshape in the chosen references.

Practice evaluates A–G, I–R, T–V, and X–Z in both written cases, plus numbers 1–9. H, S, and W remain pending. I and Y have new implementations awaiting physical-camera validation. The landmark fixtures come from the [RealSign alphabet collection](https://github.com/RealSign62/RealSign-Indian-Sign-Language-Dataset), [Indian Sign Language Alphabet Dataset](https://github.com/ayesha-hannure/Indian-Sign-Language-dataset), and [Mendeley ISL numeral photographs](https://data.mendeley.com/datasets/2tj6c7pzfk/2). The fixtures contain source paths and extracted landmark coordinates.

I/i requests face landmarks only for that target, using the same oriented buffer as the hands. It checks an inward-pointing index at the cheek beside the nose and above the mouth, an observed approach, and the existing stable hold. Missing face evidence clears approach history. Its sequence tests use constructed coordinates; no actual face-and-hand motion sample has validated these thresholds yet.

Y/y checks two pointing hands, curled remaining fingers, the spread thumb, and the opposite index at the base of the thumb-index web. The pictured target has no movement cue. Two photographed examples pass the camera-delegate/Vision/progress replay, but most corpus examples lose required joints. This is limited coverage, not live-camera validation. S's candidate hook check accepted no photographed examples because the little-finger joints were obscured; it is deliberately not registered. W stays pending because 2D overlapping open hands do not establish interlacing. Neither S nor W can award progress.

The matcher uses projected positions of Vision’s 2D joints. Practice defaults to Balanced. The added alphabet rules check the defining geometry for each sign and require confidence on the joints they use. Strict and the experimental Beginner-Friendly policy remain available internally. The reference definitions come from the ISLRTC charts listed in [ASSET_LICENSES.md](ASSET_LICENSES.md).

Confirmation requires eight accepted frames over at least 0.32 seconds. Balanced and Beginner-Friendly can tolerate up to two isolated borderline or unreadable observations when the same hands remain tracked. Only accepted frames count toward confirmation. Camera angle, occlusion, physical contact, and depth can affect the result.

On Apple silicon, this standalone Mac Catalyst check feeds local photographs through the app's camera delegate and Vision request, checks the feedback published to SwiftUI, and records a completion in an isolated test suite. Use upright photos of a V handshape and a thumbs-up, each showing one hand. The optional photo paths, in order, are RealSign `Validation/L/225.jpg`, `Validation/A/499.jpg`, `Validation/P/745.jpg`, and `Testing/B/964.jpg`, followed by `d/D149.jpg` from the ISL Alphabet Dataset and RealSign `Validation/Z/229.jpg` twice to check both case-specific progress keys.

```sh
SIGNBRIDGE_SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
xcrun --sdk macosx swiftc -target arm64-apple-ios26.0-macabi -sdk "$SIGNBRIDGE_SDK_PATH" \
  -F "$SIGNBRIDGE_SDK_PATH/System/iOSSupport/System/Library/Frameworks" \
  SignBridge_1/Matching/{ISLLetter,ISLNumber,PracticeCharacter,PoseMatchResult,ISLHandPoseMatcher,ISLAlphabetPoseMatcher,ISLContextPoseMatcher,ISLOverlapEvidence,ISLFeedbackStabilizer,LegacyASLHandPoseMatcher,HandMotionTracker,MatchDebouncer}.swift \
  SignBridge_1/Mastery/PracticeProgressStore.swift SignBridge_1/Camera/HandPoseProcessor.swift \
  Tests/ISLProcessorChecks.swift -o /tmp/signbridge-processor-checks
/tmp/signbridge-processor-checks /path/to/victory.jpg /path/to/thumbs-up.jpg
```

For a Debug Catalyst build, launch with `open -n /path/to/SignBridge_1.app --args --recognition-debug`. Practice displays the live matcher, observed and readable hand counts, rejection reason, hold progress, published feedback, and geometry score when available. The optional capture button copies two seconds of normalized hand landmarks to the local clipboard. It stores no video. To exercise the same processor with photographs, compile the check with `-D DEBUG` and add `--practice uppercase.J=/path/to/j.jpg number.3=/path/to/3.jpg --recognition-debug` after the required photo arguments.

---

### S/W image-recognition experiment

`--recognition-debug` adds an S/W-only research diagnostic. It compares the original Vision observations with a tighter region-of-interest detection, counts readable defining joints, and reports a one-second history of hand separation and joint visibility. Cropped observations never replace skeleton or matcher observations. Lost evidence and target switches clear motion history. This path cannot produce a match or record progress.

`Tools/TrainOverlapClassifier.swift` trains an experimental on-device Core ML image classifier from an explicitly supplied, extracted [RealSign dataset](https://github.com/RealSign62/RealSign-Indian-Sign-Language-Dataset), licensed CC0-1.0. It downloads nothing, checks image decoding, removes exact duplicate images, and evaluates a separate Testing split. Compile with `xcrun --sdk macosx swiftc -parse-as-library Tools/TrainOverlapClassifier.swift -o /tmp/train-overlap`, then pass the extracted root and an output `.mlmodel` path. No dataset or model is bundled with SignBridge.

The local experiment used 560 training images and 338 testing images. S was identified in 17/50 tests; W in 5/50, with one W incorrectly classified as S. The remaining 238 other-letter images were classified as other. These are limited still-image split results, with no established separation by signer. The actual Catalyst/Vision replay also rejected the S/W example photographs as `other`. The model is insufficient for practice recognition.

For optional Debug inspection, add `--sw-model /path/to/experimental.mlmodel` at launch. The model prediction is labelled experimental and uncalibrated, and is never fed into confirmation. Run the processor checks with `--recognition-debug --sw-model /path/to/experimental.mlmodel --overlap=/path/to/S.jpg,/path/to/W.jpg` to test all four case identifiers and verify they cannot award unvalidated progress.

Enabling S/W requires consented, labelled multi-signer camera sequences showing approach, the completed gesture, and release, plus unlinked little fingers, touching fists, ordinary overlapping open hands, incomplete interlacing, competing signs, and partial occlusion as explicit negatives. Signer-separated evaluation, confirmation/persistence tests, and physical-camera validation must establish that these configurations are distinguishable. Missing joints or an approach alone cannot establish hooking or interlacing.

## 🛠️ Requirements

- **Xcode:** Full Xcode with the iOS 27 SDK and Mac Catalyst support.
- **Deployment targets:** iOS 27.0 and macOS 26.0 for Mac Catalyst.
- **Hardware:** Built-in camera or external webcam with camera permissions granted

---

## 🚀 Getting Started

1. Clone the repository:
   ```bash
   git clone https://github.com/Prateek-Singh07/SignBridge.git
   cd SignBridge
   ```

2. Open the Xcode project:
   ```bash
   open SignBridge_1.xcodeproj
   ```

3. Select your target destination (e.g., **My Mac (Mac Catalyst)** or an iOS device) and click **Run** (`⌘R`).

---

## 📄 License & Attribution

- See [ASSET_LICENSES.md](ASSET_LICENSES.md) for image assets and attribution details.
