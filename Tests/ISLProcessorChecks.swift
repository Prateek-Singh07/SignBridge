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
        precondition((3...(3 + extras.count)).contains(CommandLine.arguments.count),
                     "Pass V and thumbs-up photos, optionally followed by L, A, P, B, D, Z, and z photos.")
        let correct = loadImage(CommandLine.arguments[1])
        let incorrect = loadImage(CommandLine.arguments[2])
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
        await feed(correct, frame: 30)
        precondition(processor.practiceFeedback == .unsupported)
        precondition(confirmations.count == 1 && progress.total == 1)

        let extraTargets = extras.prefix(CommandLine.arguments.count - 3)
        if !extraTargets.isEmpty {
            for (offset, character) in extraTargets.enumerated() {
                let photo = loadImage(CommandLine.arguments[offset + 3])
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
