import Foundation
import HuggingFace

enum InstallState: Equatable {
    case notInstalled
    case downloading(Double)
    case installed
    case failed(String)
}

@MainActor
final class ModelManager: ObservableObject {
    // Shared with the logic-test bundle, which compiles ModelValidation.swift directly
    // so tests run without loading the app target (and its MLX/Metal frameworks,
    // which abort at load on the iOS simulator).
    typealias ManagerError = ModelFolderValidator.Error

    @Published private(set) var models: [ModelDefinition]
    @Published private(set) var states: [String: InstallState] = [:]
    @Published private(set) var installedIDs: Set<String> = []
    @Published var selectedModelID: String {
        didSet { UserDefaults.standard.set(selectedModelID, forKey: Keys.selected) }
    }
    @Published var localOnlyMode = false

    private enum Keys {
        static let selected = "blm.selectedModelID"
    }

    private let root: URL
    private let customModelsURL: URL
    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private let fileManager = FileManager.default

    init(root: URL = AppPaths.models) {
        self.root = root
        self.customModelsURL = root.deletingLastPathComponent().appendingPathComponent("custom-models.json")
        let custom = Self.loadCustomModels(from: customModelsURL)
        self.models = ModelDefinition.builtIn + custom
        self.selectedModelID = UserDefaults.standard.string(forKey: Keys.selected) ?? ModelDefinition.builtIn[0].id
        refreshInstalled()
    }

    var selectedModel: ModelDefinition? {
        models.first { $0.id == selectedModelID }
    }

    func model(id: String) -> ModelDefinition? {
        models.first { $0.id == id }
    }

    func isInstalled(_ model: ModelDefinition) -> Bool {
        installedIDs.contains(model.id)
    }

    func state(for model: ModelDefinition) -> InstallState {
        states[model.id] ?? (installedIDs.contains(model.id) ? .installed : .notInstalled)
    }

    func directory(for model: ModelDefinition) -> URL {
        root.appendingPathComponent(model.id, isDirectory: true)
    }

    func diskBytes(for model: ModelDefinition) -> Int64 {
        Self.folderSize(directory(for: model))
    }

    var totalInstalledBytes: Int64 {
        installedIDs.reduce(0) { total, id in
            guard let definition = model(id: id) else { return total }
            return total + diskBytes(for: definition)
        }
    }

    /// Adds a search result to the list so its page and download work. Installed search results are kept between launches.
    func registerDiscovered(_ model: ModelDefinition) {
        guard !models.contains(where: { $0.id == model.id }) else { return }
        models.append(model)
    }

    // MARK: - Download

    func download(_ model: ModelDefinition) {
        guard let repo = model.repo else { return }
        guard downloadTasks[model.id] == nil else { return }
        guard !localOnlyMode else {
            states[model.id] = .failed(ManagerError.localOnlyBlocksDownload.localizedDescription)
            return
        }
        if case .unsupported(let reason) = model.runtimeStatus {
            states[model.id] = .failed(reason)
            return
        }
        registerDiscovered(model)
        let freeGB = Double(DeviceProfile.current().freeStorageBytes) / 1_000_000_000
        let needGB = model.downloadSizeGB * 1.2 + 0.2
        guard freeGB >= needGB else {
            states[model.id] = .failed(ManagerError.insufficientStorage(needGB: needGB, freeGB: freeGB).localizedDescription)
            return
        }
        states[model.id] = .downloading(0)
        downloadTasks[model.id] = Task { await self.runDownload(model, repo: repo) }
    }

    func cancelDownload(_ model: ModelDefinition) {
        downloadTasks[model.id]?.cancel()
    }

    private func runDownload(_ model: ModelDefinition, repo: String) async {
        defer { downloadTasks[model.id] = nil }
        do {
            guard let repoID = Repo.ID(rawValue: repo) else {
                throw ManagerError.invalidRepository(repo)
            }
            let client = HubClient()
            let patterns: [String]
            if model.sourceFormat == "GGUF" {
                guard let filename = model.artifactFilename else { throw ManagerError.noGGUFArtifact }
                patterns = [filename]
            } else {
                patterns = ["*.safetensors", "*.json", "*.model", "*.txt", "*.jinja"]
            }
            let snapshot = try await client.downloadSnapshot(
                of: repoID,
                revision: "main",
                matching: patterns,
                progressHandler: { @MainActor progress in
                    self.states[model.id] = .downloading(progress.fractionCompleted)
                })
            try Task.checkCancellation()

            let destination = directory(for: model)
            try? fileManager.removeItem(at: destination)
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            if let enumerator = fileManager.enumerator(
                at: snapshot,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let item as URL in enumerator {
                    let relativePath = String(item.path.dropFirst(snapshot.path.count + 1))
                    let target = destination.appendingPathComponent(relativePath)
                    let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
                    if values?.isDirectory == true {
                        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                    } else {
                        try fileManager.createDirectory(
                            at: target.deletingLastPathComponent(),
                            withIntermediateDirectories: true
                        )
                        // Hub snapshots are symlinks into a blob cache. Resolve them so the copy is self-contained.
                        try fileManager.copyItem(at: item.resolvingSymlinksInPath(), to: target)
                    }
                }
            }
            let type = try Self.validate(folder: destination)
            if let index = models.firstIndex(where: { $0.id == model.id }) {
                models[index].modelType = type
                models[index].supportsVision = ModelDefinition.visionModelTypes.contains(type)
                    && Self.hasVisionConfig(folder: destination)
            }
            saveCustomModels()
            states[model.id] = .installed
        } catch is CancellationError {
            try? fileManager.removeItem(at: directory(for: model))
            states[model.id] = .failed(ManagerError.cancelled.localizedDescription)
        } catch {
            try? fileManager.removeItem(at: directory(for: model))
            states[model.id] = .failed(error.localizedDescription)
        }
        refreshInstalled()
        saveCustomModels()
    }

    // MARK: - Import

    /// Imports an MLX folder or a single-file GGUF model folder chosen with the document picker.
    func importFolder(_ source: URL) throws -> ModelDefinition {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        let type = try Self.validate(folder: source)
        let id = "custom-" + UUID().uuidString.prefix(8).lowercased()
        let destination = root.appendingPathComponent(id, isDirectory: true)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        for item in try fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
            try fileManager.copyItem(at: item, to: destination.appendingPathComponent(item.lastPathComponent))
        }

        let definition = ModelDefinition(
            id: id,
            name: source.lastPathComponent,
            publisher: "Imported",
            repo: nil,
            parameterCount: "Unknown",
            quantization: Self.guessQuantization(from: source.lastPathComponent),
            downloadSizeGB: Double(Self.folderSize(destination)) / 1_000_000_000,
            contextLength: 4096,
            licenseName: "Check the original model card",
            licenseURL: nil,
            summary: "Imported from local files (\(type)).",
            modelType: type,
            isBuiltIn: false,
            supportsVision: ModelDefinition.visionModelTypes.contains(type) && Self.hasVisionConfig(folder: destination),
            sourceFormat: type == "gguf" ? "GGUF" : "MLX")
        models.append(definition)
        saveCustomModels()
        states[id] = .installed
        refreshInstalled()
        return definition
    }

    // MARK: - Delete

    func delete(_ model: ModelDefinition) {
        downloadTasks[model.id]?.cancel()
        try? fileManager.removeItem(at: directory(for: model))
        states[model.id] = .notInstalled
        if !model.isBuiltIn {
            models.removeAll { $0.id == model.id }
            saveCustomModels()
        }
        if selectedModelID == model.id {
            selectedModelID = installedIDs.subtracting([model.id]).sorted().first ?? ModelDefinition.builtIn[0].id
        }
        refreshInstalled()
    }

    func deleteAllBuiltInDownloads() {
        for model in models where model.isBuiltIn { delete(model) }
    }

    // MARK: - Validation

    /// Checks that a folder holds one supported GGUF file or a supported MLX model.
    /// Returns "gguf" for llama.cpp models, otherwise the config's model_type.
    // MARK: - Validation

    /// Folder validation lives in ModelValidation.swift so the logic-test bundle can
    /// compile it without the app target. Kept here as a thin wrapper for call sites.
    nonisolated static func validate(folder: URL) throws -> String {
        try ModelFolderValidator.validate(folder: folder)
    }

    /// True when config.json declares a vision encoder, so the model must run on the vision backend.
    static func hasVisionConfig(folder: URL) -> Bool {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("config.json")),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return object["vision_config"] != nil
    }

    // MARK: - Helpers

    private func refreshInstalled() {
        installedIDs = Set(models.filter { model in
            (try? Self.validate(folder: directory(for: model))) != nil
        }.map(\.id))
        for id in installedIDs { states[id] = .installed }
        for (id, state) in states where state == .installed && !installedIDs.contains(id) {
            states[id] = .notInstalled
        }
    }

    private static func folderSize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    private static func guessQuantization(from name: String) -> String {
        let lower = name.lowercased()
        for bits in ["8bit", "6bit", "4bit", "3bit", "2bit", "bf16", "fp16"] where lower.contains(bits) {
            return bits.replacingOccurrences(of: "bit", with: "-bit")
        }
        return "Unknown"
    }

    private static func loadCustomModels(from url: URL) -> [ModelDefinition] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ModelDefinition].self, from: data)) ?? []
    }

    private func saveCustomModels() {
        let custom = models.filter { !$0.isBuiltIn && (!$0.id.hasPrefix("hub-") || installedIDs.contains($0.id)) }
        if let data = try? JSONEncoder().encode(custom) {
            try? FileManager.default.createDirectory(at: customModelsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: customModelsURL, options: .atomic)
        }
    }
}
