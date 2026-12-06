import XCTest

@MainActor
final class AgentTeamTests: XCTestCase {
    private var models: [ModelDefinition] { Array(ModelDefinition.builtIn.prefix(4)) }
    private var installed: Set<String> { Set(models.map(\.id)) }

    func testNoLeaderIsIncomplete() {
        let roles = [models[1].id: AgentRole.builder]
        let status = AgentTeamValidator.status(roles: roles, models: models, installed: installed)
        XCTAssertTrue(status.problems.contains("Choose one Leader."))
        XCTAssertFalse(status.isReady)
    }

    func testTwoLeadersIsIncomplete() {
        let roles = [models[0].id: AgentRole.leader, models[1].id: .leader, models[2].id: .builder]
        XCTAssertFalse(AgentTeamValidator.status(roles: roles, models: models, installed: installed).isReady)
    }

    func testNoBuilderIsIncomplete() {
        let roles = [models[0].id: AgentRole.leader]
        XCTAssertTrue(AgentTeamValidator.status(roles: roles, models: models, installed: installed)
            .problems.contains("Choose at least one Builder."))
    }

    func testMissingLeaderModelIsFlagged() {
        let roles = [models[0].id: AgentRole.leader, models[1].id: .builder]
        let notInstalled = installed.subtracting([models[0].id])
        let status = AgentTeamValidator.status(roles: roles, models: models, installed: notInstalled)
        XCTAssertTrue(status.problems.contains { $0.contains(models[0].name) && $0.contains("not installed") })
    }

    func testMissingBuilderModelIsFlagged() {
        let roles = [models[0].id: AgentRole.leader, models[1].id: .builder]
        let notInstalled = installed.subtracting([models[1].id])
        let status = AgentTeamValidator.status(roles: roles, models: models, installed: notInstalled)
        XCTAssertFalse(status.isReady)
    }

    func testRemovedModelIsFlagged() {
        let roles = [models[0].id: AgentRole.leader, "hub-gone--model": .builder, models[2].id: .builder]
        let status = AgentTeamValidator.status(roles: roles, models: models, installed: installed)
        XCTAssertTrue(status.problems.contains { $0.contains("no longer in the library") })
    }

    func testOneInstalledModelIsIncomplete() {
        let roles = [models[0].id: AgentRole.leader, models[1].id: .builder]
        XCTAssertFalse(AgentTeamValidator.status(roles: roles, models: models, installed: [models[0].id]).isReady)
    }

    func testTwoInstalledModelsAreEnoughForOneLeaderAndOneBuilder() {
        let roles = [models[0].id: AgentRole.leader, models[1].id: .builder]
        let two = Set([models[0].id, models[1].id])
        XCTAssertTrue(AgentTeamValidator.status(roles: roles, models: models, installed: two).isReady)
    }

    func testAdditionalBuildersDoNotNeedMoreModels() {
        let roles = [models[0].id: AgentRole.leader, models[1].id: .builder, models[2].id: .builder, models[3].id: .builder]
        let status = AgentTeamValidator.status(roles: roles, models: models, installed: installed)
        guard case .ready(_, let builders) = status else { return XCTFail("expected ready") }
        XCTAssertEqual(builders.count, 3)
    }

    func testCompleteTeamIsReady() {
        let roles = [models[0].id: AgentRole.leader, models[1].id: .builder, models[2].id: .builder]
        let status = AgentTeamValidator.status(roles: roles, models: models, installed: installed)
        guard case .ready(let leader, let builders) = status else { return XCTFail("expected ready") }
        XCTAssertEqual(leader.id, models[0].id)
        XCTAssertEqual(builders.count, 2)
    }

    func testChatHiddenWhenDisabledOrInvalid() {
        let ready = AgentTeamValidator.status(roles: [models[0].id: .leader, models[1].id: .builder, models[2].id: .builder],
                                              models: models, installed: installed)
        XCTAssertTrue(AgentTeamValidator.chatAvailable(enabled: true, status: ready))
        XCTAssertFalse(AgentTeamValidator.chatAvailable(enabled: false, status: ready))
        XCTAssertFalse(AgentTeamValidator.chatAvailable(enabled: true, status: .incomplete(["x"])))
    }
}

final class AgentPlanParserTests: XCTestCase {
    func testCompleteHTMLBuilderOutputIsPreservedWhenLeaderOmitsIt() {
        let html = "<!doctype html>\n<html><head><title>Mini Game</title></head><body><h1>Play</h1></body></html>"
        let builder = "```html\n\(html)\n```"
        let reply = AgentArtifactParser.preserveHTMLArtifact(
            reply: "Here is the game.", request: "Build me an HTML game", builderOutputs: [builder])
        XCTAssertTrue(reply?.contains("```html") == true)
        XCTAssertTrue(reply?.contains("<title>Mini Game</title>") == true)
    }

    func testHTMLArtifactTitleAndDocumentAreExtracted() {
        let source = "```html\n<html><head><title>Test Page</title></head><body>Hi</body></html>\n```"
        let artifact = AgentArtifactParser.htmlArtifact(in: source)
        XCTAssertEqual(artifact?.title, "Test Page")
        XCTAssertTrue(artifact?.html.contains("<body>Hi</body>") == true)
    }

    func testHTMLAttachmentIsNotAddedToOrdinaryTextRequests() {
        let html = "```html\n<html><body>Hi</body></html>\n```"
        let reply = AgentArtifactParser.preserveHTMLArtifact(
            reply: "Done", request: "Explain this code", builderOutputs: [html])
        XCTAssertEqual(reply, "Done")
    }

    func testDirectAnswer() {
        XCTAssertEqual(AgentPlanParser.parsePlan(#"{"mode":"direct","answer":"Hi"}"#), .direct("Hi"))
    }

    func testDelegateTasks() {
        let raw = #"{"mode":"delegate","tasks":[{"builder":"Qwen","task":"Write a function"}]}"#
        XCTAssertEqual(AgentPlanParser.parsePlan(raw),
                       .delegate([AgentPlanParser.BuilderTask(builder: "Qwen", task: "Write a function")]))
    }

    func testPlainTextFallsBackToUnstructured() {
        XCTAssertEqual(AgentPlanParser.parsePlan("Just an answer."), .unstructured("Just an answer."))
    }

    func testHiddenThinkingIsRemovedBeforeParsing() {
        let raw = "<think>private steps</think>{\"mode\":\"direct\",\"answer\":\"Done\"}"
        XCTAssertEqual(AgentPlanParser.parsePlan(raw), .direct("Done"))
    }

    func testReviewFinalAndRevise() {
        XCTAssertEqual(AgentPlanParser.parseReview(#"{"mode":"final","answer":"Done"}"#), .final("Done"))
        let revise = #"{"mode":"revise","tasks":[{"builder":"Qwen","task":"Fix the loop"}]}"#
        XCTAssertEqual(AgentPlanParser.parseReview(revise),
                       .revise([AgentPlanParser.BuilderTask(builder: "Qwen", task: "Fix the loop")]))
    }
}

@MainActor
final class AgentChatStoreTests: XCTestCase {
    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("agent-\(UUID()).json")
    }

    func testConversationsPersistAndDeleteOnlyRemovesThatChat() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = AgentChatStore(fileURL: file)
        let first = store.create()
        store.append(AgentChatMessage(isUser: true, text: "Plan a trip"), to: first)
        let second = store.create()
        store.rename(second, to: "Research")
        store.delete(first)

        let reloaded = AgentChatStore(fileURL: file)
        XCTAssertEqual(reloaded.conversations.count, 1)
        XCTAssertEqual(reloaded.conversations.first?.title, "Research")
    }

    func testFirstUserMessageNamesNewConversation() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = AgentChatStore(fileURL: file)
        let id = store.create()
        store.append(AgentChatMessage(isUser: true, text: "Summarize the research notes"), to: id)
        XCTAssertEqual(store.selected?.title, "Summarize the research notes")
    }

    func testAssistantActivityIsPersistedWithItsReply() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = AgentChatStore(fileURL: file)
        let id = store.create()
        let step = AgentActivity(id: UUID(), kind: .builderRunning, agentName: "Builder", modelName: "Local model",
                                 role: "Builder", task: "Create the HTML file", status: .done,
                                 seconds: 1.2, detail: "Complete source returned", date: Date())
        store.append(AgentChatMessage(isUser: false, text: "The file is ready.", activity: [step]), to: id)

        let reloaded = AgentChatStore(fileURL: file)
        XCTAssertEqual(reloaded.selected?.messages.last?.activity, [step])
    }

    func testUnreadableStoreIsKeptNotOverwritten() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("agent-bad-\(UUID()).json")
        try Data("not json".utf8).write(to: file)
        let store = AgentChatStore(fileURL: file)
        XCTAssertNotNil(store.recoveryNotice)
        XCTAssertTrue(store.conversations.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
