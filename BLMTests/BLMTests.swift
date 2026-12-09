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

    func testBranchCreatesIndependentConversationCopy() {
        let store = temporaryStore()
        let original = store.create(modelID: "llama32-1b")
        store.rename(original, to: "Research")
        store.update(original) { $0.messages.append(ChatMessageRecord(role: .user, text: "first prompt")) }
        let branch = store.branch(original)
        XCTAssertNotNil(branch)
        XCTAssertNotEqual(branch, original)
        XCTAssertEqual(store.conversation(branch!)?.title, "Research · Branch")
        store.update(branch!) { $0.messages.append(ChatMessageRecord(role: .user, text: "alternate path")) }
        XCTAssertEqual(store.conversation(original)?.messages.count, 1)
        XCTAssertEqual(store.conversation(branch!)?.messages.count, 2)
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
    func testRejectsGGUFFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("model.gguf").path, contents: Data())
        XCTAssertThrowsError(try ModelManager.validate(folder: folder))
    }

    func testRejectsUnsupportedArchitecture() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("model.safetensors").path, contents: Data())
        FileManager.default.createFile(atPath: folder.appendingPathComponent("tokenizer.json").path, contents: Data())
        try Data(#"{"model_type":"mamba"}"#.utf8).write(to: folder.appendingPathComponent("config.json"))
        XCTAssertThrowsError(try ModelManager.validate(folder: folder))
    }
}

final class ScreenErrorHeuristicsTests: XCTestCase {
    func testFindsSpecificVisibleLoadingError() {
        let match = ScreenErrorHeuristics.match(in: ["BLM", "Something went wrong", "Try again"])
        XCTAssertEqual(match?.title, "A loading or runtime error may be visible")
        XCTAssertTrue(match?.evidence.first?.localizedCaseInsensitiveContains("something went wrong") == true)
    }

    func testIgnoresGenericDiscussionOfErrors() {
        XCTAssertNil(ScreenErrorHeuristics.match(in: ["Here are three common errors to avoid", "This guide explains debugging"]))
    }

    func testFindsPermissionFailure() {
        XCTAssertEqual(ScreenErrorHeuristics.match(in: ["Permission denied"])?.title, "A permission error may be visible")
    }
}

final class AutoErrorDetectorTests: XCTestCase {
    func testDiagnosesMemoryPressure() {
        let result = AutoErrorDetector.diagnose("Metal buffer allocation failed: out of memory")
        XCTAssertEqual(result.title, "Memory limit reached")
        XCTAssertTrue(result.formatted.contains("smaller"))
    }

    func testDiagnosesVisionProjectorFailure() {
        let result = AutoErrorDetector.diagnose("mmproj projector could not load")
        XCTAssertEqual(result.title, "Vision setup problem")
        XCTAssertTrue(result.formatted.contains("matching projector"))
    }

    func testUnknownErrorsKeepOriginalMessage() {
        let result = AutoErrorDetector.diagnose("Unexpected runtime failure")
        XCTAssertTrue(result.formatted.contains("Unexpected runtime failure"))
    }
}
