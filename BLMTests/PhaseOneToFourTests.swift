import XCTest

final class GGUFRepositoryTests: XCTestCase {
    func testQuantizationIsReadFromFileName() {
        XCTAssertEqual(GGUFRepository.quantization(for: "Llama-3.2-3B-Instruct-Q4_K_M.gguf"), "Q4_K_M")
        XCTAssertEqual(GGUFRepository.quantization(for: "model-IQ3_XS.gguf"), "IQ3_XS")
        XCTAssertEqual(GGUFRepository.quantization(for: "model-f16.gguf"), "F16")
        XCTAssertEqual(GGUFRepository.quantization(for: "model.gguf"), "Unknown")
    }

    func testProjectorFilesAreDetected() {
        XCTAssertTrue(GGUFRepository.isProjector("mmproj-model-f16.gguf"))
        XCTAssertFalse(GGUFRepository.isProjector("model-Q4_K_M.gguf"))
    }

    func testDownloadURLEncodesFileName() {
        let url = GGUFRepository.downloadURL(repo: "owner/repo", file: "my model Q4.gguf")
        XCTAssertEqual(url?.absoluteString, "https://huggingface.co/owner/repo/resolve/main/my%20model%20Q4.gguf")
    }

    func testGGUFEntryHasStableFilesystemSafeID() {
        let file = GGUFFile(name: "model-Q4_K_M.gguf", sizeBytes: 2_000_000_000, quantization: "Q4_K_M", isProjector: false)
        let entry = ModelDefinition.ggufEntry(repo: "owner/repo", file: file)
        XCTAssertEqual(entry.id, "hub-gguf-owner--repo--model-Q4_K_M")
        XCTAssertEqual(entry.sourceFormat, "GGUF")
        XCTAssertEqual(entry.ggufFileName, "model-Q4_K_M.gguf")
        XCTAssertFalse(entry.id.contains("/"))
    }
}

final class GGUFHeaderTests: XCTestCase {
    func testFileWithGGUFMagicIsAccepted() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("magic-\(UUID()).gguf")
        try Data("GGUF\u{0}\u{0}\u{0}\u{0}".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertNoThrow(try ModelManager.validateGGUFHeader(url))
    }

    func testFileWithoutMagicIsRejectedAndRemoved() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bad-\(UUID()).gguf")
        try Data("not a model".utf8).write(to: url)
        XCTAssertThrowsError(try ModelManager.validateGGUFHeader(url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testRuntimeGateMatchesLinkState() {
        #if canImport(llama)
        XCTAssertTrue(GGUFRuntime.isInferenceAvailable)
        #else
        XCTAssertFalse(GGUFRuntime.isInferenceAvailable)
        #endif
    }
}

@MainActor
final class AIBoosterTests: XCTestCase {
    private let gb = 1_073_741_824

    private func resolve(enabled: Bool = true, mode: BoosterMode = .performance, automatic: Bool = false,
                         physicalGB: Double = 12, thermal: ThermalLevel = .nominal,
                         modelGB: Double? = 2, activeBytes: Int = 0) -> BoosterDecision {
        AIBooster.resolve(enabled: enabled, mode: mode, automatic: automatic, physicalGB: physicalGB,
                          thermal: thermal, modelGB: modelGB, activeBytes: activeBytes)
    }

    func testPerformanceAppliesWhenMemoryAllows() {
        XCTAssertEqual(resolve().mode, .performance)
    }

    func testPerformanceFallsBackOnSixGigabyteDevice() {
        let decision = resolve(physicalGB: 6)
        XCTAssertEqual(decision.mode, .balanced)
        XCTAssertTrue(decision.reason.contains("8 GB"))
    }

    func testPerformanceFallsBackForLargeModel() {
        XCTAssertEqual(resolve(physicalGB: 12, modelGB: 9).mode, .balanced)
    }

    func testPerformanceFallsBackWhenWarm() {
        XCTAssertEqual(resolve(thermal: .serious).mode, .balanced)
    }

    func testHighMLXMemoryForcesMemorySaver() {
        let decision = resolve(physicalGB: 12, activeBytes: Int(Double(gb) * 9))
        XCTAssertEqual(decision.mode, .memorySaver)
    }

    func testAutomaticChoosesMemorySaverWhenHot() {
        XCTAssertEqual(resolve(mode: .performance, automatic: true, thermal: .critical).mode, .memorySaver)
        XCTAssertEqual(resolve(mode: .performance, automatic: true, thermal: .nominal).mode, .balanced)
    }

    func testDisabledBoosterUsesBalanced() {
        XCTAssertEqual(resolve(enabled: false, mode: .memorySaver).mode, .balanced)
    }

    func testCacheLimitsIncreaseWithMode() {
        XCTAssertLessThan(AIBooster.cacheLimit(for: .memorySaver), AIBooster.cacheLimit(for: .balanced))
        XCTAssertLessThan(AIBooster.cacheLimit(for: .balanced), AIBooster.cacheLimit(for: .performance))
    }

    func testTokensPerSecondUsesGeneratedTokens() {
        let record = AIBooster.RunRecord(tokens: 100, generateSeconds: 20, promptSeconds: 0.5)
        XCTAssertEqual(record.tokensPerSecond, 5.0, accuracy: 0.0001)
    }

    func testAverageIsWeightedByGenerationTime() {
        let booster = AIBooster()
        booster.clearMeasurements()
        booster.record(tokens: 20, generateSeconds: 2, promptSeconds: 0.1)
        booster.record(tokens: 30, generateSeconds: 3, promptSeconds: 0.1)
        XCTAssertEqual(booster.averageTokensPerSecond ?? 0, 10.0, accuracy: 0.0001)
        booster.clearMeasurements()
        XCTAssertNil(booster.averageTokensPerSecond)
    }

    func testEmptyRunsAreNotRecorded() {
        let booster = AIBooster()
        booster.clearMeasurements()
        booster.record(tokens: 0, generateSeconds: 1, promptSeconds: 0)
        booster.record(tokens: 5, generateSeconds: 0, promptSeconds: 0)
        XCTAssertTrue(booster.runs.isEmpty)
    }
}

@MainActor
final class OnboardingStateTests: XCTestCase {
    private func clearSavedState() {
        UserDefaults.standard.removeObject(forKey: "blm.onboarding.completed")
        UserDefaults.standard.removeObject(forKey: "blm.onboarding.device")
        UserDefaults.standard.removeObject(forKey: "blm.onboarding.walkthroughComplete")
    }

    func testCompletionPersistsAcrossInstances() {
        clearSavedState()
        let first = OnboardingState()
        first.complete(with: .iPhone)
        let second = OnboardingState()
        XCTAssertTrue(second.isComplete)
        XCTAssertEqual(second.device, .iPhone)
        XCTAssertTrue(second.shouldShowWalkthrough)
        second.reset()
        XCTAssertFalse(OnboardingState().isComplete)
    }

    func testWalkthroughCompletionPersistsAcrossInstances() {
        clearSavedState()
        let state = OnboardingState()
        state.complete(with: .iPad)
        XCTAssertTrue(state.shouldShowWalkthrough)
        state.finishWalkthrough()

        let restored = OnboardingState()
        XCTAssertTrue(restored.isComplete)
        XCTAssertFalse(restored.shouldShowWalkthrough)
    }

    func testWalkthroughCanBeReopenedFromSettings() {
        clearSavedState()
        let state = OnboardingState()
        state.complete(with: .iPad)
        state.finishWalkthrough()
        state.startWalkthrough()

        XCTAssertTrue(state.isComplete)
        XCTAssertTrue(state.shouldShowWalkthrough)
        XCTAssertTrue(OnboardingState().shouldShowWalkthrough)
    }
}

final class GGUFIntegrityTests: XCTestCase {
    func testWrongExpectedSizeIsRejectedAndRemoved() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("short-\(UUID()).gguf")
        try Data("GGUF\u{0}\u{0}\u{0}\u{0}".utf8).write(to: url)
        XCTAssertThrowsError(try ModelManager.validateGGUFHeader(url, expectedBytes: 1_000_000))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testMatchingExpectedSizeIsAccepted() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("exact-\(UUID()).gguf")
        let bytes = Data("GGUF\u{0}\u{0}\u{0}\u{0}".utf8)
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertNoThrow(try ModelManager.validateGGUFHeader(url, expectedBytes: Int64(bytes.count)))
    }
}
