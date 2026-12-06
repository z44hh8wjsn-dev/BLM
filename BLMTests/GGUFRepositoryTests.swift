import XCTest

final class GGUFRepositoryProjectorTests: XCTestCase {
    func testDetectsVisionProjectorsCaseInsensitively() {
        XCTAssertTrue(GGUFRepository.isProjector("mmproj-model-f16.gguf"))
        XCTAssertTrue(GGUFRepository.isProjector("vision/MMProj-Qwen.gguf"))
        XCTAssertFalse(GGUFRepository.isProjector("Qwen3-1.7B-Q4_K_M.gguf"))
    }

    func testReadsCommonGGUFQuantizationNames() {
        XCTAssertEqual(GGUFRepository.quantization(for: "Qwen3-1.7B-Q4_K_M.gguf"), "Q4_K_M")
        XCTAssertEqual(GGUFRepository.quantization(for: "model-IQ3_XS.gguf"), "IQ3_XS")
        XCTAssertEqual(GGUFRepository.quantization(for: "model-BF16.gguf"), "BF16")
    }

    func testProjectorMetadataEnablesVisionOnGGUFEntry() {
        let languageFile = GGUFFile(name: "model-Q4_K_M.gguf", sizeBytes: 1_000_000_000,
                                    quantization: "Q4_K_M", isProjector: false)
        let projector = GGUFFile(name: "mmproj-model-f16.gguf", sizeBytes: 100_000_000,
                                 quantization: "F16", isProjector: true)

        let textOnly = ModelDefinition.ggufEntry(repo: "owner/model", file: languageFile)
        let vision = ModelDefinition.ggufEntry(repo: "owner/model", file: languageFile, projector: projector)

        XCTAssertEqual(textOnly.sourceFormat, "GGUF")
        XCTAssertFalse(textOnly.supportsVision)
        XCTAssertTrue(vision.supportsVision)
        XCTAssertEqual(vision.ggufProjectorFileName, projector.name)
    }
}
