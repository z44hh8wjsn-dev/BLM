import XCTest

/// Tests the parsing and classification of Hugging Face search results with fixed sample data.
/// They do not contact the network, so they show the parser works, not that the live API is unchanged.
final class HubSearchTests: XCTestCase {
    private let sample = """
    [
      {"id":"mlx-community/Llama-3.2-3B-Instruct-4bit","downloads":12345,"likes":10,
       "library_name":"mlx","tags":["mlx","safetensors"],
       "siblings":[{"rfilename":"config.json"},{"rfilename":"model.safetensors","size":1800000000}]},
      {"id":"someone/Qwen2.5-7B-Instruct-GGUF","downloads":5,"library_name":"gguf","tags":["gguf"],
       "siblings":[{"rfilename":"qwen-Q4_K_M.gguf","size":4600000000}]}
    ]
    """

    private func decode() throws -> [HubSearch.Summary] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([HubSearch.Summary].self, from: Data(sample.utf8))
    }

    func testMLXResultIsCheckedAfterDownload() throws {
        let model = ModelDefinition.fromHub(try decode()[0])
        XCTAssertEqual(model.id, "hub-mlx-community--Llama-3.2-3B-Instruct-4bit")
        XCTAssertEqual(model.parameterCount, "3B")
        XCTAssertEqual(model.quantization, "4-bit")
        XCTAssertEqual(model.sourceFormat, "MLX")
        XCTAssertEqual(model.runtimeStatus, .checkAfterDownload)
        XCTAssertTrue(model.isRunnableHere)
        XCTAssertEqual(model.downloadSizeGB, 1.8, accuracy: 0.001)
    }

    func testGGUFResultSelectsSingleFileAndIsRunnable() throws {
        let model = ModelDefinition.fromHub(try decode()[1])
        XCTAssertEqual(model.sourceFormat, "GGUF")
        XCTAssertEqual(model.artifactFilename, "qwen-Q4_K_M.gguf")
        XCTAssertTrue(model.isRunnableHere)
        XCTAssertEqual(model.parameterCount, "7B")
        XCTAssertEqual(model.downloadSizeGB, 4.6, accuracy: 0.001)
    }

    func testUnknownSizeIsNotClassifiedByFit() {
        var model = ModelDefinition.builtIn[0]
        model.downloadSizeGB = 0
        XCTAssertFalse(model.sizeKnown)
        XCTAssertEqual(DeviceProfile(machineIdentifier: "t", physicalMemoryGB: 6, systemVersion: "t",
                                     freeStorageBytes: 0, totalStorageBytes: 0).fit(for: model), .unknown)
    }

    func testStorageWarningAppearsWhenSpaceIsShort() {
        let profile = DeviceProfile(machineIdentifier: "t", physicalMemoryGB: 6, systemVersion: "t",
                                    freeStorageBytes: 100_000_000, totalStorageBytes: 0)
        XCTAssertNotNil(profile.storageWarning(for: ModelDefinition.builtIn[0]))
    }

    func testMemoryWarningAppearsForLargeModel() {
        var model = ModelDefinition.builtIn[0]
        model.downloadSizeGB = 40
        let profile = DeviceProfile(machineIdentifier: "t", physicalMemoryGB: 6, systemVersion: "t",
                                    freeStorageBytes: 100_000_000_000, totalStorageBytes: 0)
        XCTAssertNotNil(profile.memoryWarning(for: model))
    }
}
