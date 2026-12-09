import SwiftUI

struct ModelsView: View {
    @EnvironmentObject private var models: ModelManager
    @State private var device = DeviceProfile.current()
    @State private var source: SourceChoice = .library
    @State private var query = ""
    @State private var sort: HubSearch.Sort = .downloads
    @State private var fitFilter: FitFilter = .usable
    @State private var hubResults: [ModelDefinition] = []
    @State private var hubStatus: HubStatus = .idle
    @State private var isResolvingSizes = false
    @State private var showImporter = false
    @State private var importError: String?
    @State private var pendingDelete: ModelDefinition?
    @State private var pendingDownload: ModelDefinition?
    @State private var variantRepo: ModelDefinition?

    enum SourceChoice: String, CaseIterable, Identifiable {
        case library = "Library"
        case all = "Hugging Face"
        case mlx = "MLX"
        case gguf = "GGUF"

        var id: String { rawValue }

        var format: HubSearch.Format? {
            switch self {
            case .library: return nil
            case .all: return .any
            case .mlx: return .mlx
            case .gguf: return .gguf
            }
        }
    }

    enum FitFilter: String, CaseIterable, Identifiable {
        case usable = "Usable"
        case recommended = "Recommended"
        case tight = "Tight Fit"
        case unusable = "Unusable"
        case all = "All"

        var id: String { rawValue }

        func includes(_ model: ModelDefinition, device: DeviceProfile) -> Bool {
            let fit = device.fit(for: model)
            let runnable = model.isRunnableHere
            switch self {
            case .usable: return runnable && (fit == .comfortable || fit == .tight)
            case .recommended: return runnable && fit == .comfortable
            case .tight: return runnable && fit == .tight
            case .unusable: return !runnable || fit == .notRecommended
            case .all: return true
            }
        }
    }

    enum HubStatus: Equatable {
        case idle
        case loading
        case loaded(Int)
        case failed(String)
        case offline
    }

    /// Changing source, query or sort restarts the search task.
    private var searchKey: String { "\(source.rawValue)|\(query)|\(sort.rawValue)" }

    private var libraryList: [ModelDefinition] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return models.models.filter { model in
            fitFilter.includes(model, device: device)
                && (needle.isEmpty
                    || model.name.localizedCaseInsensitiveContains(needle)
                    || model.publisher.localizedCaseInsensitiveContains(needle)
                    || model.parameterCount.localizedCaseInsensitiveContains(needle))
        }
    }

    var body: some View {
        NavigationStack {
            AdaptiveScrollView(maxContentWidth: 1240) {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeader(eyebrow: "Local model library", title: "Models",
                               subtitle: "Search all of Hugging Face, or use the models already on this iPad. Warnings estimate whether each model will run here.")
                        .softAppear(delay: 0.03)
                    recommendations.softAppear(delay: 0.10, distance: 12)
                    sourcePicker.softAppear(delay: 0.16, distance: 10)
                    searchRow.softAppear(delay: 0.21, distance: 10)
                    if source == .library { fitFilterBar.transition(BLMTransitions.glass) }
                    results.animation(.easeInOut(duration: 0.24), value: hubStatus)
                    Text("Searches go to huggingface.co with only the search text, format and sort order. Downloads come from Hugging Face. Warnings are estimates from this iPad's memory and storage.")
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
                }
            }
            .navigationDestination(for: ModelDefinition.self) { model in
                ModelDetailView(modelID: model.id, fallback: model)
            }
            .task(id: searchKey) { await runHubSearch() }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url):
                    do { _ = try models.importFolder(url); Haptics.success() }
                    catch { importError = error.localizedDescription; Haptics.error() }
                case .failure(let error):
                    importError = error.localizedDescription
                }
            }
            .alert("Import failed", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(importError ?? "") }
            .confirmationDialog("Delete this model?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                Button("Delete model files", role: .destructive) {
                    if let model = pendingDelete { models.delete(model) }
                    pendingDelete = nil
                }
            } message: {
                Text("This removes the downloaded files from this iPad. You can download them again later.")
            }
            .sheet(item: $variantRepo) { model in
                GGUFVariantsSheet(repo: model.repo ?? "")
            }
            .confirmationDialog("Download with warnings?", isPresented: Binding(get: { pendingDownload != nil }, set: { if !$0 { pendingDownload = nil } }), titleVisibility: .visible) {
                Button("Download anyway") {
                    if let model = pendingDownload { models.download(model) }
                    pendingDownload = nil
                }
                Button("Cancel", role: .cancel) { pendingDownload = nil }
            } message: {
                Text(downloadWarningText)
            }
        }
    }

    private var downloadWarningText: String {
        guard let model = pendingDownload else { return "" }
        return warnings(for: model).map(\.text).joined(separator: "\n")
    }

    // MARK: - Search

    private func runHubSearch() async {
        isResolvingSizes = false
        guard let format = source.format else {
            hubResults = []
            hubStatus = .loaded(0)
            return
        }
        guard !models.localOnlyMode else {
            hubResults = []
            hubStatus = .offline
            return
        }
        hubStatus = .loading
        hubResults = []
        // Debounce: when the query changes, this task is cancelled before the request is sent.
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        do {
            let summaries = try await HubSearch.search(query.trimmingCharacters(in: .whitespaces), format: format, sort: sort)
            guard !Task.isCancelled else { return }

            // Render the model cards immediately. Size lookups are a separate, best-effort
            // enrichment pass and must never hold the whole list behind a loading screen.
            hubResults = summaries.map(ModelDefinition.fromHub)
            hubStatus = .loaded(hubResults.count)
            guard !summaries.isEmpty else { return }

            isResolvingSizes = true
            let resolvedSizes = await HubSearch.resolveWeightBytes(for: summaries)
            guard !Task.isCancelled else { return }
            for index in hubResults.indices where index < resolvedSizes.count {
                if let bytes = resolvedSizes[index], bytes > 0 {
                    hubResults[index].downloadSizeGB = Double(bytes) / 1_000_000_000
                }
            }
            isResolvingSizes = false
        } catch {
            guard !Task.isCancelled else { return }
            hubResults = []
            hubStatus = .failed(error.localizedDescription)
            isResolvingSizes = false
        }
    }

    // MARK: - Layout

    private var recommendations: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "cpu").font(.system(size: 20)).foregroundStyle(Palette.silver)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Recommended for this iPad").font(.system(size: 14, weight: .semibold))
                        Text("\(device.machineIdentifier) · \(String(format: "%.0f", device.physicalMemoryGB)) GB RAM · heuristic estimates")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                }
                ForEach(device.recommendations(from: models.models)) { recommendation in
                    HStack(alignment: .firstTextBaseline) {
                        Text(recommendation.category)
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                            .frame(minWidth: 96, maxWidth: 118, alignment: .leading)
                        if let model = recommendation.model {
                            Text(model.name).font(.system(size: 12, weight: .medium))
                        } else {
                            Text("None available").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                        }
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sourcePicker: some View {
        Picker("Source", selection: $source) {
            ForEach(SourceChoice.allCases) { choice in
                Text(choice.rawValue).tag(choice)
            }
        }
        .pickerStyle(.segmented)
        .padding(4)
        .liquidGlass(cornerRadius: 16, interactive: true)
    }

    private var searchRow: some View {
        SystemGlassContainer(spacing: 12) {
            HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.4))
                TextField(source == .library ? "Search installed and built-in models" : "Search Hugging Face",
                          text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .liquidGlass(cornerRadius: 14)
            Button { showImporter = true } label: {
                Label("Import", systemImage: "folder.badge.plus")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 12)
            }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.roundedRectangle(radius: 14))
            }
        }
    }

    private var fitFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FitFilter.allCases) { option in
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { fitFilter = option }
                    } label: {
                        Text(option.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(fitFilter == option ? Color.black : Color.white.opacity(0.75))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(fitFilter == option ? Color.white : Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        if source.format != nil {
            hubSection
        } else {
            librarySection
        }
    }

    private var librarySection: some View {
        let list = libraryList
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Available models", trailing: "\(models.installedIDs.count) installed")
            if list.isEmpty {
                hint("No models match these filters.")
            }
            SystemGlassContainer(spacing: 18) {
                VStack(spacing: 12) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, model in
                        modelCard(model)
                            .softAppear(delay: 0.025 + Double(index) * 0.025, distance: 14, scale: 0.985)
                            .transition(BLMTransitions.glass)
                    }
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: list.map(\.id))
    }

    @ViewBuilder
    private var hubSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            hubHeader
            switch hubStatus {
            case .idle:
                hint("Type at least two letters. Results are sorted by downloads.")
            case .loading:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Searching…").font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                }
            case .loaded(let count):
                if count == 0 {
                    hint(query.isEmpty ? "No models were returned." : "No models matched “\(query)”.")
                } else {
                    SystemGlassContainer(spacing: 18) {
                        VStack(spacing: 12) {
                            ForEach(Array(hubResults.enumerated()), id: \.element.id) { index, model in
                                modelCard(model)
                                    .softAppear(delay: 0.025 + Double(index) * 0.025, distance: 14, scale: 0.985)
                                    .transition(BLMTransitions.glass)
                            }
                        }
                    }
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 10) {
                    hint(message)
                    Button("Try again") { Task { await runHubSearch() } }
                        .font(.system(size: 12, weight: .semibold))
                }
            case .offline:
                hint("Search is off in local-only mode. Turn it off in Settings to search Hugging Face.")
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: hubResults.map(\.id))
    }

    private var hubHeader: some View {
        HStack {
            Text("Hugging Face · \(source.format?.rawValue ?? "")".uppercased())
                .font(.system(size: 10, weight: .bold)).tracking(1.6)
                .foregroundStyle(.white.opacity(0.42))
            Spacer()
            if isResolvingSizes {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini)
                    Text("Resolving sizes").font(.system(size: 10)).foregroundStyle(Palette.secondaryText)
                }
                .transition(.opacity)
            }
            Menu {
                Picker("Sort", selection: $sort) {
                    ForEach(HubSearch.Sort.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            } label: {
                Label(sort.title, systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .semibold))
            }
        }
    }

    private func sectionHeader(_ title: String, trailing: String) -> some View {
        HStack {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.6)
                .foregroundStyle(.white.opacity(0.42))
            Spacer()
            if !trailing.isEmpty {
                Text(trailing.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.secondaryText)
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.45))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Cards

    private func warnings(for model: ModelDefinition) -> [ModelWarning] {
        ModelWarnings.evaluate(model, device: device, installed: models.isInstalled(model))
    }

    private func modelCard(_ model: ModelDefinition) -> some View {
        GlassPanel(tint: Palette.frost, interactive: models.selectedModelID == model.id) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top) {
                    NavigationLink(value: model) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(model.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            Text(model.publisher).font(.system(size: 10)).foregroundStyle(.white.opacity(0.42))
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if models.selectedModelID == model.id {
                        badge("IN USE")
                    }
                }
                Text(model.summary).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        chip(model.parameterCount)
                        chip(model.quantization)
                        chip(model.sizeLabel)
                        chip(device.fit(for: model).label)
                        chip(model.sourceFormat ?? "MLX")
                        if let tag = model.pipelineTag { chip(tag) }
                        if !model.isBuiltIn { chip("Imported") }
                    }
                }
                ForEach(warnings(for: model)) { warning in
                    Label(warning.text, systemImage: icon(for: warning.level))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(warning.level == .blocking ? 0.9 : 0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
                actions(model)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func icon(for level: ModelWarning.Level) -> String {
        switch level {
        case .blocking: return "xmark.octagon"
        case .caution: return "exclamationmark.triangle"
        case .info: return "info.circle"
        }
    }

    @ViewBuilder
    private func actions(_ model: ModelDefinition) -> some View {
        switch models.state(for: model) {
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: fraction)
                    .tint(Palette.frost)
                    .animation(.easeOut(duration: 0.25), value: fraction)
                HStack {
                    Text("Downloading model files…").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text("\(Int(fraction * 100))%").font(.system(size: 10, weight: .semibold).monospacedDigit())
                    Button("Cancel") { models.cancelDownload(model) }.font(.system(size: 11))
                }
            }
        case .installed:
            HStack {
                Label("Installed", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
                Spacer()
                Button(role: .destructive) { pendingDelete = model } label: {
                    Text("Delete").font(.system(size: 11))
                }
                Button {
                    models.selectedModelID = model.id
                    Haptics.tap()
                } label: {
                    Text(models.selectedModelID == model.id ? "Selected" : "Use model")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.white.opacity(0.1), in: Capsule())
                }
                .disabled(models.selectedModelID == model.id || !model.isRunnableHere)
                .buttonStyle(PressableButtonStyle())
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
                if model.repo != nil, model.isRunnableHere {
                    Button { requestDownload(model) } label: {
                        Label("Retry download", systemImage: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                    }
                }
            }
        case .notInstalled:
            switch model.runtimeStatus {
            case .unsupported(let reason):
                VStack(alignment: .leading, spacing: 10) {
                    Text(reason).font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.sourceFormat == "GGUF", let repo = model.repo {
                        Button { variantRepo = model } label: {
                            Label("Choose a quantization", systemImage: "square.stack.3d.down.right")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(PressableButtonStyle())
                        .accessibilityLabel("Choose a quantization for \(repo)")
                    }
                }
            case .ready, .checkAfterDownload:
                if model.repo != nil {
                    Button { requestDownload(model) } label: {
                        HStack {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("Download model")
                            Spacer()
                            Text(model.sizeLabel)
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(12)
                        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(PressableButtonStyle())
                } else {
                    Text("Imported model files were removed. Delete this entry or import again.")
                        .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }

    /// Downloads straight away when there are no warnings. Otherwise asks the user to confirm first.
    private func requestDownload(_ model: ModelDefinition) {
        if ModelWarnings.needsConfirmation(warnings(for: model)) {
            pendingDownload = model
        } else {
            models.download(model)
        }
    }

    private func chip(_ value: String) -> some View {
        Text(value).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.62))
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.white.opacity(0.07), in: Capsule())
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.system(size: 8, weight: .heavy)).tracking(1)
            .foregroundStyle(.black).padding(.horizontal, 8).padding(.vertical, 5)
            .background(Palette.frost, in: Capsule())
    }
}
