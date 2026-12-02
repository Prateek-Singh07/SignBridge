import AVFoundation
import Combine
import CoreGraphics
import Foundation
import ImageIO

/// Feeds known photographs through the camera delegate without opening the camera.
@main
enum ISLProcessorChecks {
    @MainActor
    static func main() async {
        let extras: [PracticeCharacter] = [
            .lowercase(.l), .lowercase(.a), .lowercase(.p), .uppercase(.b), .uppercase(.d), .uppercase(.z), .lowercase(.z)
        ]
        var arguments = Array(CommandLine.arguments.dropFirst()).filter { $0 != "--recognition-debug" }
        if let flag = arguments.firstIndex(of: "--sw-model") { arguments.removeSubrange(flag...min(flag + 1, arguments.count - 1)) }
        let overlapInputs = arguments.first(where: { $0.hasPrefix("--overlap=") })?.dropFirst("--overlap=".count).split(separator: ",").map(String.init)
        arguments.removeAll { $0.hasPrefix("--overlap=") }
        let inputs = Array(arguments.prefix { $0 != "--practice" })
        let repairs = Array(arguments.dropFirst(min(inputs.count + 1, arguments.count)))
        precondition((2...(2 + extras.count)).contains(inputs.count),
                     "Pass V and thumbs-up photos, optionally followed by L, A, P, B, D, Z, and z photos.")
        let correct = loadImage(inputs[0])
        let incorrect = loadImage(inputs[1])
        let output = AVCaptureVideoDataOutput()
        let connection = AVCaptureConnection(inputPorts: [], output: output)
        let processor = HandPoseProcessor()
        let suite = "signbridge-processor-checks-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = PracticeProgressStore(defaults: defaults)

        var target = PracticeCharacter.lowercase(.v)
        var attempt = UUID()
        var publishedFeedback: [ISLPracticeFeedback] = []
        var confirmations: [ISLPracticeConfirmation] = []
        let feedbackSubscription = processor.$practiceFeedback.sink {
            precondition(Thread.isMainThread, "Feedback must reach SwiftUI on the main thread.")
            publishedFeedback.append($0)
        }
        let confirmationSubscription = processor.practiceConfirmations.sink {
            precondition(Thread.isMainThread, "Confirmation must reach SwiftUI on the main thread.")
            precondition($0.character == target && $0.attemptID == attempt, "A stale target confirmed.")
            precondition(processor.practiceFeedback == .correct, "Publish feedback before confirming practice.")
            confirmations.append($0)
            progress.record($0)
        }
        defer {
            feedbackSubscription.cancel()
            confirmationSubscription.cancel()
        }

        func select(_ character: PracticeCharacter) {
            target = character
            attempt = UUID()
            processor.setRecognitionTarget(.practice(character, attemptID: attempt))
            precondition(processor.practiceFeedback == .noHand, "Changing targets must clear stale feedback.")
            #if DEBUG
            precondition(processor.practiceDiagnostic == nil, "Changing targets must clear stale diagnostics.")
            #endif
        }

        func feed(_ image: CVPixelBuffer, frame: Int) async {
            let sample = sampleBuffer(from: image, frame: frame)
            await withCheckedContinuation { continuation in
                processor.processingQueue.async(execute: DispatchWorkItem {
                    processor.captureOutput(output, didOutput: sample, from: connection)
                    DispatchQueue.main.async { continuation.resume() }
                })
            }
        }

        select(.lowercase(.v))
        for frame in 0..<12 {
            await feed(incorrect, frame: frame)
        }
        precondition(processor.detectedHands.count == 1, "Vision should detect the incorrect hand.")
        if case .incorrect = processor.practiceFeedback {} else {
            preconditionFailure("Expected a corrective hint, got \(processor.practiceFeedback).")
        }
        precondition(confirmations.isEmpty && progress.total == 0)

        for frame in 12..<22 {
            await feed(correct, frame: frame)
            precondition(confirmations.count == (frame >= 19 ? 1 : 0), "Confirm only after the steady hold.")
        }
        precondition(publishedFeedback.contains(.holdSteady) && processor.practiceFeedback == .correct)
        precondition(progress.record(for: .lowercase(.v))?.count == 1)
        precondition(PracticeProgressStore(defaults: defaults).record(for: .lowercase(.v))?.count == 1)

        for frame in 22..<26 {
            await feed(incorrect, frame: frame)
        }
        if case .incorrect = processor.practiceFeedback {} else {
            preconditionFailure("Moving out of the target pose must replace confirmation with guidance.")
        }
        precondition(confirmations.count == 1 && progress.total == 1)

        select(.lowercase(.t))
        for frame in 26..<30 {
            await feed(correct, frame: frame)
        }
        precondition(processor.practiceFeedback == .incorrect("Bring both hands into view for this sign."))
        select(.lowercase(.i))
        for frame in 30..<34 { await feed(correct, frame: frame) }
        precondition(processor.practiceFeedback != .correct && processor.practiceFeedback != .unsupported,
                     "I must evaluate its own face and pointing geometry, without confirming a V photograph.")
        precondition(confirmations.count == 1 && progress.total == 1)

        let extraTargets = extras.prefix(inputs.count - 2)
        if !extraTargets.isEmpty {
            for (offset, character) in extraTargets.enumerated() {
                let photo = loadImage(inputs[offset + 2])
                select(character)
                for frame in 0..<10 {
                    await feed(photo, frame: 40 + 10 * offset + frame)
                }
                precondition(processor.practiceFeedback == .correct, "Expected \(character.name) to confirm, got \(processor.practiceFeedback).")
                precondition(progress.record(for: character)?.count == 1)
            }
            precondition(confirmations.count == extraTargets.count + 1 && progress.total == extraTargets.count + 1)
            precondition(PracticeProgressStore(defaults: defaults).total == progress.total)
        }
        for (offset, repair) in repairs.enumerated() {
            let pair = repair.split(separator: "=", maxSplits: 1)
            let all = PracticeCategory.allCases.flatMap(\.characters)
            guard pair.count == 2, let character = all.first(where: { $0.practiceProgressKey == pair[0] }) else {
                preconditionFailure("Pass practice photos as <progress-key>=<photo-path>.")
            }
            let photo = loadImage(String(pair[1]))
            let start = 200 + 13 * offset
            select(character)
            let earlierConfirmations = confirmations.count
            for frame in start..<(start + 3) { await feed(incorrect, frame: frame) }
            precondition(confirmations.count == earlierConfirmations)
            for frame in (start + 3)..<(start + 13) { await feed(photo, frame: frame) }
            if processor.practiceFeedback != .correct {
                for hand in processor.detectedHands {
                    let joints = hand.landmarks.sorted { $0.key < $1.key }
                    print("Hand \(hand.id):", joints.map { "\($0.key)=\($0.value.confidence)" }.joined(separator: " "))
                }
            }
            precondition(processor.practiceFeedback == .correct,
                         "Expected \(character.practiceProgressKey), got \(processor.practiceFeedback).")
            precondition(confirmations.count == earlierConfirmations + 1)
            precondition(PracticeProgressStore(defaults: defaults).record(for: character)?.count == 1)
            #if DEBUG
            if HandPoseProcessor.showsPracticeDiagnostic {
                let diagnostic = processor.practiceDiagnostic
                precondition(diagnostic?.character == character && diagnostic?.attemptID == attempt
                             && diagnostic?.result.acceptedFrames == ISLFeedbackStabilizer.requiredFrames
                             && diagnostic?.result.assessment == .matching && diagnostic?.result.feedback == .correct
                             && diagnostic?.frameNumber == 13, "Diagnostic must reflect the selected camera delegate target.")
            }
            #endif
        }
        if let overlapInputs {
            precondition(overlapInputs.count == 2, "Pass --overlap=<S photograph>,<W photograph>")
            let earlierTotal = progress.total
            for (i, character) in [PracticeCharacter.uppercase(.s), .lowercase(.s), .uppercase(.w), .lowercase(.w)].enumerated() {
                select(character)
                let photo = loadImage(overlapInputs[i / 2])
                for frame in 0..<12 { await feed(photo, frame: 900 + i * 40 + frame) }
                precondition(processor.practiceFeedback == .unsupported && progress.total == earlierTotal,
                             "Unvalidated overlap evidence must not enable practice success.")
                #if DEBUG
                let diagnostic = processor.practiceDiagnostic
                precondition(diagnostic?.character == character && diagnostic?.result.confirmation == nil)
                precondition(diagnostic?.overlapEvidence?.contains("Hook/interlacing unverified; no completion.") == true)
                if CommandLine.arguments.contains("--sw-model") {
                    precondition(diagnostic?.overlapEvidence?.contains("experimental image model") == true)
                    precondition(diagnostic?.overlapEvidence?.contains("(uncalibrated)") == true,
                                 "The image model must actually run through Vision, rather than report hand presence.")
                }
                print(character.practiceProgressKey, diagnostic?.overlapEvidence ?? "missing evidence")
                #endif
                for frame in 12..<18 { await feed(incorrect, frame: 900 + i * 40 + frame) }
                precondition(progress.total == earlierTotal && processor.practiceFeedback == .unsupported)
            }
            precondition(PracticeProgressStore(defaults: defaults).total == earlierTotal)
        }
        print("Passed AVFoundation frame ingestion, Vision landmarks, main-thread feedback and confirmation, target changes, and isolated practice progress.")
    }

    private static func loadImage(_ path: String) -> CVPixelBuffer {
        let url = URL(fileURLWithPath: path) as CFURL
        guard let source = CGImageSourceCreateWithURL(url, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            preconditionFailure("Cannot load \(path).")
        }
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        let pixels = buffer!
        CVPixelBufferLockBaseAddress(pixels, [])
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixels), width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixels
    }

    private static func sampleBuffer(from image: CVPixelBuffer, frame: Int) -> CMSampleBuffer {
        var format: CMVideoFormatDescription?
        precondition(CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image, formatDescriptionOut: &format) == noErr)
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 20), presentationTimeStamp: CMTime(value: Int64(frame), timescale: 20),
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        precondition(CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: image, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &sample
        ) == noErr)
        return sample!
    }
}
