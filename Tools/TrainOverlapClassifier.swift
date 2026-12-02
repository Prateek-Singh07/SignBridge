import CreateML
import CryptoKit
import Foundation
import ImageIO

/// Research tool, not an app build step. Input: extracted RealSign Training/Testing
/// directories (CC0-1.0); output: an unbundled experimental Core ML model.
/// Still-image split metrics cannot validate physical linking or interlacing.
@main enum TrainOverlapClassifier {
    static func main() throws {
        precondition(CommandLine.arguments.count == 3, "Pass extracted dataset root and output .mlmodel path")
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        var hashes = Set<String>()
        var train: [String: [URL]] = [:]
        var test: [(String, URL)] = []
        for split in ["Training", "Testing"] {
            for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" {
                let name = String(letter)
                let label = name == "S" || name == "W" ? name : "other"
                let dir = root.appendingPathComponent(split).appendingPathComponent(name)
                let paths = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                    .filter { $0.pathExtension.lowercased() == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                let limit = split == "Training" ? (label == "other" ? 15 : 100) : (label == "other" ? 10 : 50)
                for i in 0..<min(limit, paths.count) {
                    let url = paths[i * paths.count / min(limit, paths.count)]
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                          image.width > 0, image.height > 0 else { print("Skipped undecodable image", url.path); continue }
                    let digest = SHA256.hash(data: try Data(contentsOf: url)).description
                    guard hashes.insert(digest).inserted else { continue }
                    if split == "Training" { train[label, default: []].append(url) }
                    else { test.append((name, url)) }
                }
            }
        }
        print("Source: https://github.com/RealSign62/RealSign-Indian-Sign-Language-Dataset (CC0-1.0)")
        print("Training counts", train.mapValues(\.count), "test", test.count, "exact duplicates removed; signer separation NOT established")
        let params = MLImageClassifier.ModelParameters(validation: .none, maxIterations: 25, augmentation: [],
            algorithm: .transferLearning(featureExtractor: .scenePrint(revision: 2), classifier: .logisticRegressor))
        let model = try MLImageClassifier(trainingData: .filesByLabel(train), parameters: params)
        try model.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        var counts: [String: [String: Int]] = [:]
        for (label, url) in test {
            let predicted = try model.prediction(from: url)
            counts[label, default: [:]][predicted, default: 0] += 1
        }
        print("Held-out image confusion (actual letter -> predicted class):", counts)
        print("NOT validated: unlinked little fingers, ordinary overlapping hands, partial interlacing, temporal sequences, unseen signers, live camera. Do not register for practice success.")
    }
}
