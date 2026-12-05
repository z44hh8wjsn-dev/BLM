import XCTest

/// Unit tests for logic that does not need a model, a GPU, or a device.
/// These have NOT been run yet. Run them with Product ▸ Test in Xcode on macOS.
final class ThinkingFilterTests: XCTestCase {
    func testHidesCompletedThinkingBlock() {
        let result = ThinkingFilter.process("<think>plan the answer</think>Hello there.")
        XCTAssertEqual(result.visible, "Hello there.")
        XCTAssertFalse(result.isThinking)
    }

    func testReportsOpenThinkingBlockWhileStreaming() {
        let result = ThinkingFilter.process("Answer so far <think>still reasoning")
        XCTAssertEqual(result.visible, "Answer so far")
        XCTAssertTrue(result.isThinking)
    }

    func testPassesPlainTextThrough() {
        XCTAssertEqual(ThinkingFilter.process("  plain  ").visible, "plain")
    }
}

final class PromptBuilderTests: XCTestCase {
    func testKeepsNewestMessagesWithinBudget() {
        let messages = (0..<10).map { index in
            ChatMessageRecord(role: index.isMultiple(of: 2) ? .user : .assistant, text: String(repeating: "x", count: 100) + "\(index)")
        }
        let history = PromptBuilder.history(for: messages, system: "", characterBudget: 350)
        // Roughly three 100-character messages fit in a 350-character budget.
        XCTAssertLessThanOrEqual(history.count, 4)
        XCTAssertGreaterThan(history.count, 0)
    }

    func testSkipsErroredAndEmptyAssistantMessages() {
        let messages = [
            ChatMessageRecord(role: .user, text: "hi"),
            ChatMessageRecord(role: .assistant, text: "", errorText: "boom"),
            ChatMessageRecord(role: .assistant, text: ""),
        ]
        let history = PromptBuilder.history(for: messages, system: "", characterBudget: 10_000)
        XCTAssertEqual(history.count, 1)
    }

    func testRendersAttachedDocumentIntoPrompt() {
        let document = AttachedDocument(name: "notes.md", sizeBytes: 10, text: "Body text", wasTruncated: false)
        let rendered = PromptBuilder.render(ChatMessageRecord(role: .user, text: "Summarize", attachments: [document]))
        XCTAssertTrue(rendered.contains("Summarize"))
        XCTAssertTrue(rendered.contains("Body text"))
        XCTAssertTrue(rendered.contains("notes.md"))
    }

    func testGGUFPromptIncludesSystemAndRoleLabels() {
        let messages = [
            ChatMessageRecord(role: .user, text: "Hello"),
            ChatMessageRecord(role: .assistant, text: "Hi there")
        ]
        let prompt = PromptBuilder.ggufPrompt(for: messages, system: "Be concise", characterBudget: 1000)
        XCTAssertTrue(prompt.contains("System:"))
        XCTAssertTrue(prompt.contains("Be concise"))
        XCTAssertTrue(prompt.contains("User:"))
        XCTAssertTrue(prompt.contains("Assistant:"))
        XCTAssertTrue(prompt.hasSuffix("Assistant:\n"))
    }
}

@MainActor
final class ConversationStoreTests: XCTestCase {
    private func temporaryStore() -> ConversationStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        return ConversationStore(fileURL: url)
    }

    func testCreateRenameAndDelete() {
        let store = temporaryStore()
        let id = store.create(modelID: "llama32-1b")
        store.rename(id, to: "Trip ideas")
        XCTAssertEqual(store.conversation(id)?.title, "Trip ideas")
        store.delete(id)
        XCTAssertNil(store.conversation(id))
    }

    func testSearchMatchesTitleAndMessages() {
        let store = temporaryStore()
        let first = store.create(modelID: nil)
        store.update(first) { $0.messages.append(ChatMessageRecord(role: .user, text: "about kayaking")) }
        let second = store.create(modelID: nil)
        store.rename(second, to: "Tax questions")
        XCTAssertEqual(store.search("kayak").map(\.id), [first])
        XCTAssertEqual(store.search("tax").map(\.id), [second])
    }
}

final class DeviceProfileTests: XCTestCase {
    private func profile(memoryGB: Double) -> DeviceProfile {
        DeviceProfile(machineIdentifier: "test", physicalMemoryGB: memoryGB, systemVersion: "test",
                      freeStorageBytes: 0, totalStorageBytes: 0)
    }

    func testSmallModelIsComfortableOn6GB() {
        let small = ModelDefinition.builtIn.first { $0.id == "llama32-1b" }!
        XCTAssertEqual(profile(memoryGB: 6).fit(for: small), .comfortable)
    }

    func testLargerModelIsNeverMarkedComfortableWhenEstimateExceedsBudget() {
        let large = ModelDefinition.builtIn.first { $0.id == "llama32-3b" }!
        XCTAssertNotEqual(profile(memoryGB: 6).fit(for: large), .comfortable)
    }

    func testBestOverallDoesNotPickLargestModelBlindly() {
        let recommendations = profile(memoryGB: 6).recommendations(from: ModelDefinition.builtIn)
        let best = recommendations.first { $0.category == "Best overall" }?.model
        XCTAssertNotEqual(best?.id, "llama32-3b", "3B should not be the default recommendation on 6 GB")
    }
}

final class ModelValidationTests: XCTestCase {
    func testAcceptsOneNonEmptyGGUFFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("model.gguf").path, contents: Data([1, 2, 3]))
        XCTAssertEqual(try ModelFolderValidator.validate(folder: folder), "gguf")
        try? FileManager.default.removeItem(at: folder)
    }

    func testRejectsMultipleGGUFFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("model.gguf").path, contents: Data([1]))
        FileManager.default.createFile(atPath: folder.appendingPathComponent("other.gguf").path, contents: Data([2]))
        XCTAssertThrowsError(try ModelFolderValidator.validate(folder: folder))
        try? FileManager.default.removeItem(at: folder)
    }

    func testRejectsUnsupportedArchitecture() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("model.safetensors").path, contents: Data())
        FileManager.default.createFile(atPath: folder.appendingPathComponent("tokenizer.json").path, contents: Data())
        try Data(#"{"model_type":"mamba"}"#.utf8).write(to: folder.appendingPathComponent("config.json"))
        XCTAssertThrowsError(try ModelFolderValidator.validate(folder: folder))
    }
}
