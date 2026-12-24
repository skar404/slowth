import CoreML
import CoreVideo
import CryptoKit
import Foundation

/// Frozen single-backbone model. Scores are already joint probabilities; no routing gate.
final class FlatClassifier: SurfaceClassifying {
    static let version = "flat-11-seed7-20261015"
    static let metadataSHA256 = "5759a56cccb193afc60faaf6ae8ecbda2838059eb7318afe04df0e87f4b923c9"
    enum Candidate {
        case current
        case flat12
        case flat13
        case flat14
        case flat15
        case flat16
        case flat18
        #if DEBUG
        case iphone13ProMax
        #endif

        var identity: (resource: String, version: String, metadataSHA256: String) {
            switch self {
            case .flat13:
                return ("FlatDetector13", "flat-13-seed7-20261027",
                        "35211614cd836f8ef6c074edf0df80256bf41fed469bb89a51cb3d5fc020fc1e")
            case .flat12:
                return ("FlatDetector12", "flat-12-seed7-20261027",
                        "d117451e29c1cf4c3f004e049f1c040abc44ec6ec6a0b5dfcc8b2275b91cbeab")
            case .current:
                return ("FlatDetector", FlatClassifier.version, FlatClassifier.metadataSHA256)
            case .flat18:
                return ("FlatDetector18", "flat-18-seed7-20261219",
                        "15bbc8f23a31381b0d42cd8bd819b422ae6948ada9263e052e7c344b92e25356")
            case .flat16:
                return ("FlatDetector16", "flat-16-seed7-20261218",
                        "ae3bfb08cd90010021b0e23f1421a7ee8125b2aa106d14567f9026bc01a4a7e3")
            case .flat15:
                return ("FlatDetector15", "flat-15-seed7-20261028",
                        "6c99991c66cc6deee7d31794a0b1846198f44170dc8c14dce7ebaaa0e142540d")
            case .flat14:
                return ("FlatDetector14", "flat-14-seed7-20261028",
                        "59d058f4ce0c63fb3395065902f100a13a4ae7010d507fcc54d0e0dbd436aacf")
            #if DEBUG
            case .iphone13ProMax:
                return ("FlatDetectorIPhone13ProMax", "flat-11-seed7-iphone13promax-20261026",
                        "405d40f624fdc377f061a4d4837a2dcc081dfa77faf3ae638d9cb3cf05bffabb")
            #endif
            }
        }

        /// Thresholds chosen again on validation after the model was frozen. The exported metadata and
        /// its hash stay as they are; see docs/FLAT_MODEL.md, "Flat 18 thresholds".
        var recalibratedThresholds: [SurfaceClass: Double] {
            switch self {
            case .flat18: return [.youtubeShorts: 0.999978, .facebookReels: 0.996848]
            default: return [:]
            }
        }
    }

    /// Flat 16+ (contract v9) appends these short-video classes after the eleven v8 classes.
    /// Their apps are blocked whole by pause-only protection, so the probabilities only
    /// count toward `.other` here and never select a shield.
    static let shortVideoOtherClasses = ["snapchat_spotlight", "tiktok_video"]
    static let supportedLabelSets = [SurfaceClass.allCases.map(\.rawValue),
                                     SurfaceClass.allCases.map(\.rawValue) + shortVideoOtherClasses]

    let metadata: SurfaceModelMetadata
    private let model: MLModel
    private let imageResizer: ModelImageResizer

    init(bundle: Bundle = .main, candidate: Candidate = .current, computeUnits: MLComputeUnits = .cpuAndNeuralEngine) throws {
        let identity = candidate.identity
        guard let url = bundle.url(forResource: identity.resource + "Metadata", withExtension: "json") else {
            throw SurfaceClassifierError.metadataMissing
        }
        let data = try Data(contentsOf: url)
        guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == identity.metadataSHA256 else {
            throw SurfaceClassifierError.invalidMetadata
        }
        metadata = try JSONDecoder().decode(SurfaceModelMetadata.self, from: data)
            .replacingThresholds(candidate.recalibratedThresholds)
        guard let modelURL = bundle.url(forResource: identity.resource, withExtension: "mlmodelc") else {
            throw SurfaceClassifierError.modelMissing
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits
        model = try MLModel(contentsOf: modelURL, configuration: configuration)
        let creator = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String] ?? [:]
        let labels = creator["classes"].flatMap { $0.data(using: .utf8) }
        guard metadata.modelVersion == identity.version,
              creator["modelVersion"] == identity.version,
              creator["checkpointSHA256"] == metadata.checkpointSHA256,
              creator["experimental"] == "true",
              let labels, Self.supportedLabelSets.contains(try JSONDecoder().decode([String].self, from: labels)) else {
            throw SurfaceClassifierError.invalidMetadata
        }
        imageResizer = try ModelImageResizer(width: metadata.inputWidth, height: metadata.inputHeight)
    }

    static func prediction(probabilities: [Double], enabledApps: Set<SurfaceApp>) throws -> SurfacePrediction {
        let extra = Self.shortVideoOtherClasses.count
        try CascadePolicy.validateProbabilities(probabilities, count: probabilities.count == 11 + extra ? 11 + extra : 11)
        let classes = SurfaceClass.allCases
        let apps: [SurfaceApp] = [.youtube, .youtube, .instagram, .instagram, .instagram, .other,
                                  .facebook, .facebook, .facebook, .x, .x]
        let shortVideoOther = probabilities.dropFirst(classes.count).reduce(0, +)
        var totals: [SurfaceApp: Double] = [.other: shortVideoOther]
        var scores: [SurfaceClass: Double] = [.otherApp: shortVideoOther]
        for index in classes.indices {
            totals[apps[index], default: 0] += probabilities[index]
            scores[classes[index], default: 0] += enabledApps.contains(apps[index]) || apps[index] == .other ? probabilities[index] : 0
        }
        func conditional(_ index: Int) -> Double {
            let total = totals[apps[index], default: 0]
            return total > 0 ? probabilities[index] / total : 0
        }
        return SurfacePrediction(appProbabilities: totals,
            youtubeContentProbabilities: [.shorts: conditional(0), .normal: conditional(1)],
            instagramContentProbabilities: [.reels: conditional(2), .stories: conditional(3), .normal: conditional(4)],
            facebookContentProbabilities: [.reels: conditional(6), .stories: conditional(7), .normal: conditional(8)],
            xContentProbabilities: [.reels: conditional(9), .normal: conditional(10)], flatProbabilities: scores)
    }

    func predict(pixelBuffer: CVPixelBuffer, enabledApps: Set<SurfaceApp>) throws -> SurfacePrediction {
        let start = ProcessInfo.processInfo.systemUptime
        let buffer = try imageResizer.resize(pixelBuffer)
        let resized = ProcessInfo.processInfo.systemUptime
        let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)]))
        guard let values = output.featureValue(for: "probabilities")?.multiArrayValue else {
            throw SurfaceClassifierError.missingOutput("probabilities")
        }
        var result = try Self.prediction(probabilities: (0..<values.count).map { values[$0].doubleValue }, enabledApps: enabledApps)
        let end = ProcessInfo.processInfo.systemUptime
        result.timings = SurfaceInferenceTimings(resizeMS: (resized-start)*1000, routerMS: 0,
            specialistMS: (end-resized)*1000, totalMS: (end-start)*1000, specialist: "flat11")
        return result
    }

    func copyModelInputBGRA() throws -> (data: Data, width: Int, height: Int, bytesPerRow: Int) {
        let copy = try imageResizer.copyCurrentBGRABytes()
        return (copy.data, imageResizer.width, imageResizer.height, copy.bytesPerRow)
    }
}
