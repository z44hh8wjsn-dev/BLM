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
    enum ManagerError: LocalizedError {
        case invalidRepository(String)
        case insufficientStorage(needGB: Double, freeGB: Double)
        case localOnlyBlocksDownload
        case missingFiles
        case ggufNotSupported
        case unsupportedArchitecture(String)
        case notGGUF
        case incompleteDownload(expected: Int64, actual: Int64)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .invalidRepository(let repo):
                return "“\(repo)” is not a valid Hugging Face repository."
            case .insufficientStorage(let need, let free):
                return String(format: "Not enough free storage. This model needs about %.1f GB; %.1f GB is free.", need, free)
            case .localOnlyBlocksDownload:
                return "Local-only mode is on, so downloads are disabled. Turn it off in Settings to download."
            case .missingFiles:
                return "The folder is missing config.json, tokenizer files, or .safetensors weights."
            case .ggufNotSupported:
                return "The folder importer accepts MLX model folders only. Download GGUF files from Models → Hugging Face → GGUF."
            case .unsupportedArchitecture(let type):
                return "This model’s architecture “\(type)” is not supported. Supported: \(ModelDefinition.supportedModelTypes.sorted().joined(separator: ", "))."
            case .incompleteDownload(let expected, let actual):
                return "The download is incomplete: \(actual) bytes arrived, \(expected) were expected. It was discarded."
            case .notGGUF:
                return "The file does not start with the GGUF header, so it is not a GGUF model."
            case .cancelled:
                return "Download cancelled."
            }
        }
    }

    @Published private(set) var models: [ModelDefinition]
    @Published private(set) var states: [String: InstallState] = [:]
    @Published private(set) var installedIDs: Set<String> = []
    @Published private(set) var projectorStates: [String: InstallState] = [:]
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

    func projectorURL(for model: ModelDefinition) -> URL? {
        guard let fileName = model.ggufProjectorFileName else { return nil }
        let url = directory(for: model).appendingPathComponent(fileName)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func projectorState(for model: ModelDefinition) -> InstallState {
        if let state = projectorStates[model.id] {
            switch state {
            case .downloading, .failed:
                return state
            case .installed, .notInstalled:
                break
            }
        }
        return projectorURL(for: model) != nil ? .installed : .notInstalled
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
            let snapshot = try await client.downloadSnapshot(
                of: repoID,
                revision: "main",
                matching: ["*.safetensors", "*.json", "*.model", "*.txt", "*.jinja"],
                progressHandler: { @MainActor progress in
                    self.states[model.id] = .downloading(progress.fractionCompleted)
                })
            try Task.checkCancellation()

            let destination = directory(for: model)
            try? fileManager.removeItem(at: destination)
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            for item in try fileManager.contentsOfDirectory(at: snapshot, includingPropertiesForKeys: nil) {
                // Hub snapshots are symlinks into a blob cache. Resolve them so the copy is self-contained.
                try fileManager.copyItem(at: item.resolvingSymlinksInPath(),
                                         to: destination.appendingPathComponent(item.lastPathComponent))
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
    }

    /// Downloads a language-model GGUF. Projector files are deliberately excluded from the model list.
    func downloadGGUF(_ file: GGUFFile, repo: String) {
        guard !file.isProjector else { return }
        guard GGUFRuntime.isInferenceAvailable else {
            let message = GGUFRuntime.unavailableReason
            let model = ModelDefinition.ggufEntry(repo: repo, file: file)
            states[model.id] = .failed(message)
            return
        }
        let baseEntry = ModelDefinition.ggufEntry(repo: repo, file: file)
        let model = models.first(where: { $0.id == baseEntry.id }) ?? baseEntry
        guard downloadTasks[model.id] == nil else { return }
        guard !localOnlyMode else {
            states[model.id] = .failed(ManagerError.localOnlyBlocksDownload.localizedDescription)
            return
        }
        registerDiscovered(model)
        let freeGB = Double(DeviceProfile.current().freeStorageBytes) / 1_000_000_000
        let needGB = Double(file.sizeBytes) / 1_000_000_000 * 1.05 + 0.2
        guard freeGB >= needGB else {
            states[model.id] = .failed(ManagerError.insufficientStorage(needGB: needGB, freeGB: freeGB).localizedDescription)
            return
        }
        guard let url = GGUFRepository.downloadURL(repo: repo, file: file.name) else {
            states[model.id] = .failed("“\(file.name)” could not be turned into a download address.")
            return
        }
        states[model.id] = .downloading(0)
        let folder = directory(for: model)
        downloadTasks[model.id] = Task {
            await self.runGGUFDownload(model, url: url, expectedBytes: file.sizeBytes,
                                       destination: folder.appendingPathComponent(file.name),
                                       resumeURL: folder.appendingPathComponent("resume.data"))
        }
    }

    /// Downloads a matching mmproj GGUF beside an installed language model.
    /// The base model remains usable for text even if a projector download fails.
    func downloadGGUFProjector(_ projector: GGUFFile, repo: String, for model: ModelDefinition) {
        guard projector.isProjector, model.sourceFormat == "GGUF", isInstalled(model) else { return }
        guard GGUFRuntime.isVisionAvailable else {
            projectorStates[model.id] = .failed(GGUFRuntime.visionUnavailableReason)
            return
        }
        let taskKey = model.id + "::projector"
        guard downloadTasks[taskKey] == nil else { return }
        guard !localOnlyMode else {
            projectorStates[model.id] = .failed(ManagerError.localOnlyBlocksDownload.localizedDescription)
            return
        }
        let freeGB = Double(DeviceProfile.current().freeStorageBytes) / 1_000_000_000
        let needGB = Double(projector.sizeBytes) / 1_000_000_000 * 1.05 + 0.1
        guard freeGB >= needGB else {
            projectorStates[model.id] = .failed(ManagerError.insufficientStorage(needGB: needGB, freeGB: freeGB).localizedDescription)
            return
        }
        guard let url = GGUFRepository.downloadURL(repo: repo, file: projector.name) else {
            projectorStates[model.id] = .failed("The projector file could not be turned into a download address.")
            return
        }
        projectorStates[model.id] = .downloading(0)
        let folder = directory(for: model)
        let safeName = projector.name.replacingOccurrences(of: "/", with: "--")
        let destination = folder.appendingPathComponent(projector.name)
        let resumeURL = folder.appendingPathComponent(".resume-\(safeName).data")
        downloadTasks[taskKey] = Task {
            await self.runGGUFProjectorDownload(model, projector: projector, url: url,
                                                destination: destination, resumeURL: resumeURL,
                                                taskKey: taskKey)
        }
    }

    func cancelProjectorDownload(for model: ModelDefinition) {
        downloadTasks[model.id + "::projector"]?.cancel()
    }

    private func runGGUFProjectorDownload(_ model: ModelDefinition, projector: GGUFFile, url: URL,
                                          destination: URL, resumeURL: URL, taskKey: String) async {
        defer { downloadTasks[taskKey] = nil }
        let id = model.id
        let downloader = GGUFDownloader(destination: destination, resumeURL: resumeURL) { [weak self] fraction in
            Task { @MainActor in self?.projectorStates[id] = .downloading(fraction) }
        }
        do {
            _ = try await downloader.download(from: url)
            try Self.validateGGUFHeader(destination, expectedBytes: projector.sizeBytes)
            if let index = models.firstIndex(where: { $0.id == model.id }) {
                let previousProjector = models[index].ggufProjectorFileName
                models[index].ggufProjectorFileName = projector.name
                models[index].supportsVision = true
                if let previousProjector, previousProjector != projector.name {
                    let previousURL = directory(for: model).appendingPathComponent(previousProjector)
                    try? fileManager.removeItem(at: previousURL)
                }
            }
            projectorStates[id] = .installed
            refreshInstalled()
            saveCustomModels()
        } catch is CancellationError {
            projectorStates[id] = projectorURL(for: model) != nil ? .installed : .notInstalled
        } catch {
            projectorStates[id] = .failed(error.localizedDescription)
        }
    }

    private func runGGUFDownload(_ model: ModelDefinition, url: URL, expectedBytes: Int64,
                                 destination: URL, resumeURL: URL) async {
        defer { downloadTasks[model.id] = nil }
        let id = model.id
        let downloader = GGUFDownloader(destination: destination, resumeURL: resumeURL) { [weak self] fraction in
            Task { @MainActor in self?.states[id] = .downloading(fraction) }
        }
        do {
            _ = try await downloader.download(from: url)
            try Self.validateGGUFHeader(destination, expectedBytes: expectedBytes)
            states[id] = .installed
        } catch is CancellationError {
            let canResume = FileManager.default.fileExists(atPath: resumeURL.path)
            states[id] = .failed(ManagerError.cancelled.localizedDescription + (canResume ? " Download again to resume." : ""))
        } catch {
            states[id] = .failed(error.localizedDescription)
        }
        refreshInstalled()
        saveCustomModels()
    }

    /// A GGUF file starts with the bytes "GGUF". Anything else is removed rather than kept as an installed model.
    /// The two-argument form also checks the completed size, so a truncated download is discarded.
    static nonisolated func validateGGUFHeader(_ file: URL, expectedBytes: Int64) throws {
        let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1)
        guard size == expectedBytes else {
            try? FileManager.default.removeItem(at: file)
            throw ManagerError.incompleteDownload(expected: expectedBytes, actual: size)
        }
        try validateGGUFHeader(file)
    }

    static nonisolated func validateGGUFHeader(_ file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let magic = try handle.read(upToCount: 4) ?? Data()
        guard magic == Data("GGUF".utf8) else {
            try? FileManager.default.removeItem(at: file)
            throw ManagerError.notGGUF
        }
    }

    /// Whether a model's files are complete on disk. GGUF entries need their single file; MLX folders need validation.
    private static func isInstalledOnDisk(_ model: ModelDefinition, _ folder: URL) -> Bool {
        if model.sourceFormat == "GGUF" {
            guard let file = model.ggufFileName else { return false }
            return FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path)
        }
        return (try? validate(folder: folder)) != nil
    }

    // MARK: - Import

    /// Imports an MLX-format model folder chosen with the document picker.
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
            supportsVision: ModelDefinition.visionModelTypes.contains(type) && Self.hasVisionConfig(folder: destination))
        models.append(definition)
        saveCustomModels()
        states[id] = .installed
        refreshInstalled()
        return definition
    }

    // MARK: - Delete

    func delete(_ model: ModelDefinition) {
        downloadTasks[model.id]?.cancel()
        downloadTasks[model.id + "::projector"]?.cancel()
        projectorStates[model.id] = nil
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

    /// Checks that a folder holds a loadable MLX model. Returns the config's model_type.
    static nonisolated func validate(folder: URL) throws -> String {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        if names.contains(where: { $0.lowercased().hasSuffix(".gguf") }) {
            throw ManagerError.ggufNotSupported
        }
        let hasWeights = names.contains { $0.hasSuffix(".safetensors") }
        let hasConfig = names.contains("config.json")
        let hasTokenizer = names.contains("tokenizer.json") || names.contains("tokenizer_config.json") || names.contains("tokenizer.model")
        guard hasWeights, hasConfig, hasTokenizer else { throw ManagerError.missingFiles }

        let data = try Data(contentsOf: folder.appendingPathComponent("config.json"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let type = (object?["model_type"] as? String) ?? "unknown"
        guard ModelDefinition.supportedModelTypes.contains(type) else {
            throw ManagerError.unsupportedArchitecture(type)
        }
        return type
    }

    /// True when config.json declares a vision encoder, so the model must run on the vision backend.
    static nonisolated func hasVisionConfig(folder: URL) -> Bool {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("config.json")),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return object["vision_config"] != nil
    }

    // MARK: - Helpers

    private func refreshInstalled() {
        for index in models.indices where models[index].sourceFormat == "GGUF" {
            guard let projectorName = models[index].ggufProjectorFileName else { continue }
            let projectorPath = directory(for: models[index]).appendingPathComponent(projectorName).path
            if !fileManager.fileExists(atPath: projectorPath) {
                models[index].ggufProjectorFileName = nil
                models[index].supportsVision = false
            }
        }
        installedIDs = Set(models.filter { model in
            Self.isInstalledOnDisk(model, directory(for: model))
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
