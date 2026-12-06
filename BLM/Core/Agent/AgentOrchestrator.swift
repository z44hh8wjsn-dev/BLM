import Foundation
import MLXLMCommon

/// Runs an Agent Chat turn. The Leader plans, Builders run in sequence on their own models, the Leader reviews,
/// and the final answer is saved with the activity that produced it. Every step is a real model call.
@MainActor
final class AgentOrchestrator: ObservableObject {
    static let maxReviewRounds = 2
    /// Builders run one after another. One MLX model is loaded at a time, so this is 1 and is not configurable.
    static let maxParallelModels = 1
    private static let builderTokenLimit = 800

    @Published private(set) var isRunning = false
    @Published private(set) var activity: [AgentActivity] = []
    @Published private(set) var notice: String?

    private let engine: InferenceEngine
    private let models: ModelManager
    private let booster: AIBooster
    private let chats: AgentChatStore
    private let generation: GenerationService
    private var task: Task<Void, Never>?
    private var log: [AgentActivity] = []

    init(engine: InferenceEngine, models: ModelManager, booster: AIBooster,
         chats: AgentChatStore, generation: GenerationService) {
        self.engine = engine
        self.models = models
        self.booster = booster
        self.chats = chats
        self.generation = generation
    }

    /// Starts a turn. Refused when the team is not ready, or when a regular chat reply is running.
    func send(_ text: String, to conversationID: UUID, team: AgentTeamStatus) {
        guard !isRunning else { return }
        guard case .ready(let leader, let builders) = team else {
            notice = "Agent Chat needs a complete team. Repair it in Agent Mode."
            return
        }
        guard !generation.isGenerating else {
            notice = "Finish the chat reply in progress first."
            return
        }
        notice = nil
        chats.append(AgentChatMessage(isUser: true, text: text), to: conversationID)
        isRunning = true
        InferenceLease.setAgentRunning(true)
        log = []
        activity = []
        task = Task {
            await self.run(request: text, conversationID: conversationID, leader: leader, builders: builders)
        }
    }

    /// Cancels the active step. MLX stops generating on the next token, and the turn then releases the model.
    func stop() {
        guard isRunning else { return }
        notice = "Stopping…"
        task?.cancel()
    }

    private func run(request: String, conversationID: UUID, leader: AgentMember, builders: [AgentMember]) async {
        var finalText: String?
        do {
            let analysis = start(.leaderAnalyzing, agent: "Leader", model: leader.name, role: "Leader",
                                 task: "Analyze the request")
            let planStarted = Date()
            let planRaw = try await complete(leader, system: AgentPrompts.leaderPlan(builders), user: request)
            finish(analysis, status: .done, seconds: elapsed(since: planStarted))

            switch AgentPlanParser.parsePlan(planRaw) {
            case .direct(let answer):
                note(.leaderPlan, agent: "Leader", model: leader.name, role: "Leader", detail: "Answered directly. No Builders were needed.")
                finalText = answer
            case .unstructured(let text):
                note(.note, agent: "Leader", model: leader.name, role: "Leader",
                     detail: "The plan was not in the expected format, so the Leader's reply is used directly.")
                finalText = text
            case .delegate(let tasks):
                note(.leaderPlan, agent: "Leader", model: leader.name, role: "Leader",
                     detail: "Planned \(tasks.count) task(s) for the Builders.")
                var results = try await runBuilders(tasks, request: request, builders: builders)
                finalText = try await reviewLoop(request: request, leader: leader, builders: builders,
                                                 results: &results)
            default:
                break
            }
            note(.finalAnswer, agent: "Leader", model: leader.name, role: "Leader", detail: "Final answer prepared.")
        } catch is CancellationError {
            closeRunning(detail: "Stopped before this step finished.")
            note(.stopped, agent: "Leader", model: leader.name, role: "Leader", detail: "Stopped by the user.")
            finalText = "Stopped."
        } catch {
            note(.failed, agent: "Leader", model: leader.name, role: "Leader", detail: error.localizedDescription)
            finalText = error.localizedDescription
        }

        chats.append(AgentChatMessage(isUser: false, text: finalText ?? "No answer was produced.", activity: log),
                     to: conversationID)
        await engine.unload()
        activity = []
        log = []
        isRunning = false
        task = nil
        InferenceLease.setAgentRunning(false)
    }

    /// The Leader reviews the Builders' results and either finishes or asks for a bounded number of revisions.
    private func reviewLoop(request: String, leader: AgentMember, builders: [AgentMember],
                            results: inout [(name: String, task: String, output: String)]) async throws -> String {
        var round = 0
        while true {
            try Task.checkCancellation()
            let review = start(.leaderReview, agent: "Leader", model: leader.name, role: "Leader",
                               task: "Review \(results.count) result(s)")
            let started = Date()
            let raw = try await complete(
                leader,
                system: AgentPrompts.review(canRevise: round < Self.maxReviewRounds),
                user: AgentPrompts.reviewInput(request: request, results: results))
            finish(review, status: .done, seconds: elapsed(since: started))

            switch AgentPlanParser.parseReview(raw) {
            case .final(let answer):
                return answer
            case .revise(let tasks) where round < Self.maxReviewRounds:
                round += 1
                note(.revisionRequested, agent: "Leader", model: leader.name, role: "Leader",
                     detail: "Requested \(tasks.count) revision(s), round \(round) of \(Self.maxReviewRounds).")
                results += try await runBuilders(tasks, request: request, builders: builders)
            case .unstructured(let text):
                return text
            default:
                return results.last?.output ?? "The Leader could not produce a final answer."
            }
        }
    }

    /// Runs each task on its Builder's model, strictly one after another (maxParallelModels = 1).
    /// There is no task group here, so no two models are ever loaded together.
    private func runBuilders(_ tasks: [AgentPlanParser.BuilderTask], request: String,
                             builders: [AgentMember]) async throws -> [(name: String, task: String, output: String)] {
        var results: [(name: String, task: String, output: String)] = []
        for item in tasks {
            try Task.checkCancellation()
            guard let member = builders.first(where: { matches($0.name, item.builder) }) else {
                note(.failed, agent: item.builder, model: "—", role: "Builder", task: item.task,
                     detail: "No Builder with this name is in the team.")
                continue
            }
            note(.taskAssigned, agent: member.name, model: member.name, role: "Builder", task: item.task,
                 detail: "Assigned by the Leader.")
            let running = start(.builderRunning, agent: member.name, model: member.name, role: "Builder", task: item.task)
            let started = Date()
            let output = try await complete(member, system: AgentPrompts.builder(name: member.name),
                                            user: AgentPrompts.builderInput(request: request, task: item.task),
                                            tokenLimit: Self.builderTokenLimit)
            finish(running, status: .done, seconds: elapsed(since: started),
                   detail: AgentPlanParser.clip(output, 1200))
            results.append((name: member.name, task: item.task, output: output))
        }
        return results
    }

    /// Steps still marked running when a turn ends are closed, so the log never shows work in progress after a stop.
    private func closeRunning(detail: String) {
        for index in log.indices where log[index].status == .running {
            log[index].status = .failed
            log[index].detail = detail
        }
        activity = log
    }

    private func matches(_ name: String, _ requested: String) -> Bool {
        let a = name.lowercased(), b = requested.lowercased()
        return a == b || a.contains(b) || b.contains(a)
    }

    /// One real model call. Loads the model if needed, streams the reply, and records the MLX timings.
    private func complete(_ member: AgentMember, system: String, user: String,
                          tokenLimit: Int = 1024) async throws -> String {
        guard let model = models.model(id: member.id) else { throw AgentRunError.modelMissing(member.name) }
        try await engine.load(modelID: model.id, directory: models.directory(for: model), vision: false)
        let active = await engine.activeMemoryBytes()
        let decision = booster.decision(modelGB: model.downloadSizeGB, mlxActiveBytes: active)
        await engine.setCacheLimit(bytes: decision.cacheLimitBytes)

        let messages: [Chat.Message] = [.system(system), .user(user)]
        let stream = try await engine.streamDetails(
            messages, options: InferenceEngine.Options(maxTokens: tokenLimit, temperature: 0.4))
        var raw = ""
        for try await event in stream {
            try Task.checkCancellation()
            switch event {
            case .chunk(let text):
                raw += text
            case .info(let info):
                booster.record(tokens: info.generationTokenCount, generateSeconds: info.generateTime,
                               promptSeconds: info.promptTime)
            default:
                break
            }
        }
        if decision.mode.unloadsAfterReply {
            await engine.unload()
        }
        return AgentPlanParser.visibleText(raw)
    }

    private func start(_ kind: AgentActivity.Kind, agent: String, model: String, role: String, task: String? = nil) -> UUID {
        let item = AgentActivity(id: UUID(), kind: kind, agentName: agent, modelName: model, role: role,
                                 task: task, status: .running, seconds: nil, detail: nil, date: Date())
        log.append(item)
        activity = log
        return item.id
    }

    private func finish(_ id: UUID, status: AgentActivity.Status, seconds: Double? = nil, detail: String? = nil) {
        guard let index = log.firstIndex(where: { $0.id == id }) else { return }
        log[index].status = status
        log[index].seconds = seconds
        if let detail { log[index].detail = detail }
        activity = log
    }

    private func note(_ kind: AgentActivity.Kind, agent: String, model: String, role: String,
                      task: String? = nil, detail: String) {
        let item = AgentActivity(id: UUID(), kind: kind, agentName: agent, modelName: model, role: role,
                                 task: task, status: kind == .failed ? .failed : .done,
                                 seconds: nil, detail: detail, date: Date())
        log.append(item)
        activity = log
    }

    private func elapsed(since start: Date) -> Double {
        Date().timeIntervalSince(start)
    }
}
