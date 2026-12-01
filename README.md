# SignBridge 🤟

SignBridge is a native SwiftUI app for learning Indian Sign Language (ISL) letters and numbers. It uses Apple Vision to show live hand landmarks alongside bundled references.

## Features

- **Practice Mode & Coach**
  - Choose Uppercase Alphabet (A–Z), Lowercase Alphabet (a–z), or Numbers (1–9) from Practice Mode.
  - Each category uses the existing Target Sign card, Practice Coach, live camera, and character navigation.
  - Both written cases share the ISLRTC letter references. Numbers have original line illustrations based on the ISLRTC chart.
- **Hand Tracking & Legacy Recognition**
  - Apple Vision tracks up to two hands and overlays a skeleton.
  - ISL practice checks L, T, V, X, their lowercase equivalents, and digits 1, 2, and 5. Feedback requires a steady sequence of camera landmarks.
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
xcrun --sdk macosx swiftc SignBridge_1/Matching/{ISLLetter,ISLNumber,PracticeCharacter,PoseMatchResult,ISLHandPoseMatcher,ISLAlphabetPoseMatcher,ISLFeedbackStabilizer}.swift SignBridge_1/Mastery/PracticeProgressStore.swift Tests/ISLMatchingChecks.swift -o /tmp/signbridge-isl-checks
/tmp/signbridge-isl-checks
```

The check includes a tolerance matrix for bend, angle, spacing, size, and distance across the supported targets. It also compares each pose to competing gestures. V and number 2 share the same handshape in the chosen references.

Practice evaluates A–G, L, O, P, T, U, V, X, and Z in both written cases, plus numbers 1, 2, and 5. The other characters can be practised with the reference and are marked pending. Tests replay Apple Vision landmarks extracted from selected samples in the [RealSign alphabet collection](https://github.com/RealSign62/RealSign-Indian-Sign-Language-Dataset) and [Indian Sign Language Alphabet Dataset](https://github.com/ayesha-hannure/Indian-Sign-Language-dataset). The fixture lists the original sample paths and contains landmark coordinates only.

The matcher uses projected positions of Vision’s 2D joints. Practice defaults to Balanced. The added alphabet rules check the defining geometry for each sign and require confidence on the joints they use. Strict and the experimental Beginner-Friendly policy remain available internally. The reference definitions come from the ISLRTC charts listed in [ASSET_LICENSES.md](ASSET_LICENSES.md).

Confirmation requires eight accepted frames over at least 0.32 seconds. Balanced and Beginner-Friendly can tolerate up to two isolated borderline or unreadable observations when the same hands remain tracked. Only accepted frames count toward confirmation. Camera angle, occlusion, physical contact, and depth can affect the result.

On Apple silicon, this standalone Mac Catalyst check feeds local photographs through the app's camera delegate and Vision request, checks the feedback published to SwiftUI, and records a completion in an isolated test suite. Use upright photos of a V handshape and a thumbs-up, each showing one hand. The optional photo paths, in order, are RealSign `Validation/L/225.jpg`, `Validation/A/499.jpg`, `Validation/P/745.jpg`, and `Testing/B/964.jpg`, followed by `d/D149.jpg` from the ISL Alphabet Dataset and RealSign `Validation/Z/229.jpg` twice to check both case-specific progress keys.

```sh
SIGNBRIDGE_SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
xcrun --sdk macosx swiftc -target arm64-apple-ios26.0-macabi -sdk "$SIGNBRIDGE_SDK_PATH" \
  -F "$SIGNBRIDGE_SDK_PATH/System/iOSSupport/System/Library/Frameworks" \
  SignBridge_1/Matching/{ISLLetter,ISLNumber,PracticeCharacter,PoseMatchResult,ISLHandPoseMatcher,ISLAlphabetPoseMatcher,ISLFeedbackStabilizer,LegacyASLHandPoseMatcher,HandMotionTracker,MatchDebouncer}.swift \
  SignBridge_1/Mastery/PracticeProgressStore.swift SignBridge_1/Camera/HandPoseProcessor.swift \
  Tests/ISLProcessorChecks.swift -o /tmp/signbridge-processor-checks
/tmp/signbridge-processor-checks /path/to/victory.jpg /path/to/thumbs-up.jpg
```

---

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
