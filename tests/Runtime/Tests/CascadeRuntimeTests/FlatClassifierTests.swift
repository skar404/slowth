import XCTest
@testable import CascadeRuntime

final class FlatClassifierTests: XCTestCase {
    func testFlat18CompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT18_BUNDLE"] else {
            throw XCTSkip("Set FLAT18_BUNDLE to the Flat 18 bundle")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let model = try FlatClassifier(bundle: bundle, candidate: .flat18, computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-18-seed7-20261219")
        XCTAssertEqual(model.metadata.requiredConsecutiveHits, 3)
        XCTAssertEqual(model.metadata.effectiveObservationWindowFrames, 5)
        XCTAssertEqual(model.metadata.threshold(for: .youtubeShorts), 0.999978)
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.count, 11)
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertThrowsError(try FlatClassifier(bundle: bundle, candidate: .flat16, computeUnits: .cpuOnly))
        XCTAssertThrowsError(try FlatClassifier(bundle: Bundle.main, candidate: .flat18, computeUnits: .cpuOnly))
    }

    /// Only Shorts and Facebook Reels were chosen again; every other threshold is the exported one.
    func testFlat18RecalibratedThresholds() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("RealtimeShield/FlatDetector18Metadata.json"))
        let exported = try JSONDecoder().decode(SurfaceModelMetadata.self, from: data)
        let used = exported.replacingThresholds(FlatClassifier.Candidate.flat18.recalibratedThresholds)
        XCTAssertEqual(exported.threshold(for: .youtubeShorts), 1)
        XCTAssertEqual(used.threshold(for: .youtubeShorts), 0.999978)
        XCTAssertEqual(used.threshold(for: .facebookReels), 0.996848)
        let changed = exported.confidenceThresholds.filter { used.confidenceThresholds[$0.key] != $0.value }
        XCTAssertEqual(Set(changed.keys), ["youtube_shorts", "facebook_reels"])
        XCTAssertEqual(used.confidenceThresholds.count, exported.confidenceThresholds.count)
        XCTAssertEqual(FlatClassifier.Candidate.flat16.recalibratedThresholds, [:])
        XCTAssertNil(used.replacingThresholds([.xNormal: 0.5]).threshold(for: .xNormal))
    }

    func testFlat16CompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT16_BUNDLE"] else {
            throw XCTSkip("Set FLAT16_BUNDLE to the Flat 16 bundle")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let model = try FlatClassifier(bundle: bundle, candidate: .flat16, computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-16-seed7-20261218")
        XCTAssertEqual(model.metadata.requiredConsecutiveHits, 3)
        XCTAssertEqual(model.metadata.effectiveObservationWindowFrames, 5)
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.count, 11)
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertThrowsError(try FlatClassifier(bundle: bundle, candidate: .flat15, computeUnits: .cpuOnly))
        XCTAssertThrowsError(try FlatClassifier(bundle: Bundle.main, candidate: .flat16, computeUnits: .cpuOnly))
    }

    func testFlat15CompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT15_BUNDLE"] else {
            throw XCTSkip("Set FLAT15_BUNDLE to the Flat 15 bundle")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let model = try FlatClassifier(bundle: bundle, candidate: .flat15, computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-15-seed7-20261028")
        XCTAssertEqual(model.metadata.requiredConsecutiveHits, 3)
        XCTAssertEqual(model.metadata.effectiveObservationWindowFrames, 5)
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.count, 11)
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertThrowsError(try FlatClassifier(bundle: bundle, candidate: .flat13, computeUnits: .cpuOnly))
        XCTAssertThrowsError(try FlatClassifier(bundle: Bundle.main, candidate: .flat15, computeUnits: .cpuOnly))
    }

    func testFlat14CompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT14_BUNDLE"] else {
            throw XCTSkip("Set FLAT14_BUNDLE to the Flat 14 bundle")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let model = try FlatClassifier(bundle: bundle, candidate: .flat14, computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-14-seed7-20261028")
        XCTAssertEqual(model.metadata.requiredConsecutiveHits, 3)
        XCTAssertEqual(model.metadata.effectiveObservationWindowFrames, 5)
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.count, 11)
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertThrowsError(try FlatClassifier(bundle: bundle, candidate: .flat13, computeUnits: .cpuOnly))
        XCTAssertThrowsError(try FlatClassifier(bundle: Bundle.main, candidate: .flat14, computeUnits: .cpuOnly))
    }

    func testFlat13CompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT13_BUNDLE"] else {
            throw XCTSkip("Set FLAT13_BUNDLE to the Flat 13 bundle")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let model = try FlatClassifier(bundle: bundle, candidate: .flat13, computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-13-seed7-20261027")
        XCTAssertEqual(model.metadata.requiredConsecutiveHits, 3)
        XCTAssertEqual(model.metadata.effectiveObservationWindowFrames, 5)
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.count, 11)
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertThrowsError(try FlatClassifier(bundle: bundle, computeUnits: .cpuOnly))
    }

    func testFlat12CompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT12_BUNDLE"] else {
            throw XCTSkip("Set FLAT12_BUNDLE to the Flat 12 bundle")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let model = try FlatClassifier(bundle: bundle, candidate: .flat12, computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-12-seed7-20261027")
        XCTAssertEqual(model.metadata.requiredConsecutiveHits, 3)
        XCTAssertEqual(model.metadata.effectiveObservationWindowFrames, 5)
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.count, 11)
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertThrowsError(try FlatClassifier(bundle: bundle, computeUnits: .cpuOnly))
    }

    #if DEBUG
    func testCandidateCompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT_CANDIDATE_BUNDLE"] else {
            throw XCTSkip("Set FLAT_CANDIDATE_BUNDLE to the candidate bundle")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let model = try FlatClassifier(bundle: bundle, candidate: .iphone13ProMax, computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-11-seed7-iphone13promax-20261026")
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.count, 11)
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertNil(result.routing)
        // A candidate bundle cannot silently stand in for the default.
        XCTAssertThrowsError(try FlatClassifier(bundle: bundle, computeUnits: .cpuOnly))
    }
    #endif

    func testDirectScoresAndDisabledApps() throws {
        let values: [Double] = [0.02,0.03,0.04,0.05,0.06,0.1,0.1,0.1,0.1,0.3,0.1]
        let prediction = try FlatClassifier.prediction(probabilities: values, enabledApps: Set(SurfaceApp.allCases))
        XCTAssertNil(prediction.routing)
        XCTAssertEqual(prediction.topClass, .xReels)
        for (index, label) in SurfaceClass.allCases.enumerated() {
            XCTAssertEqual(prediction.probability(for: label), values[index])
        }
        let disabled = try FlatClassifier.prediction(probabilities: values, enabledApps: [.youtube])
        XCTAssertEqual(disabled.probability(for: .xReels), 0)
        XCTAssertEqual(disabled.probability(for: .youtubeShorts), values[0])
        XCTAssertThrowsError(try FlatClassifier.prediction(probabilities: [1], enabledApps: []))
        XCTAssertThrowsError(try FlatClassifier.prediction(probabilities: Array(repeating: .nan, count: 11), enabledApps: []))
    }

    /// Flat 16 (contract v9) appends snapchat_spotlight and tiktok_video. Those apps are
    /// blocked whole elsewhere, so their mass counts as other_app and never selects a shield.
    func testShortVideoOtherClassesCountAsOtherApp() throws {
        let values: [Double] = [0.02,0.03,0.04,0.05,0.06,0.1,0.05,0.05,0.05,0.05,0.05,0.15,0.3]
        let prediction = try FlatClassifier.prediction(probabilities: values, enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(prediction.topClass, .otherApp)
        XCTAssertEqual(prediction.probability(for: .otherApp), 0.55, accuracy: 1e-12)
        XCTAssertEqual(prediction.appProbabilities[.other] ?? 0, 0.55, accuracy: 1e-12)
        XCTAssertEqual(prediction.jointProbabilities.values.reduce(0, +), 1, accuracy: 1e-12)
        for (index, label) in SurfaceClass.allCases.enumerated() where label != .otherApp {
            XCTAssertEqual(prediction.probability(for: label), values[index])
        }
        XCTAssertThrowsError(try FlatClassifier.prediction(probabilities: Array(values.prefix(12)), enabledApps: []))
    }

    func testCompiledBundle() throws {
        guard let path = ProcessInfo.processInfo.environment["FLAT_BUNDLE"] else {
            throw XCTSkip("Set FLAT_BUNDLE to a compiled model bundle")
        }
        let model = try FlatClassifier(bundle: XCTUnwrap(Bundle(path: path)), computeUnits: .cpuOnly)
        XCTAssertEqual(model.metadata.modelVersion, "flat-11-seed7-20261015")
        XCTAssertEqual(model.metadata.requiredConsecutiveHits, 3)
        XCTAssertEqual(model.metadata.effectiveObservationWindowFrames, 5)
        XCTAssertEqual(model.metadata.confidenceThresholds.count, 6)
        let result = try model.predict(pixelBuffer: ClassifierTests().buffer(), enabledApps: Set(SurfaceApp.allCases))
        XCTAssertEqual(result.jointProbabilities.values.reduce(0, +), 1, accuracy: 0.00001)
        XCTAssertNil(result.routing)
        XCTAssertEqual(result.jointProbabilities.count, 11)
    }
}
