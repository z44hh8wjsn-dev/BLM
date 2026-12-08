import SwiftUI

/// Lists every GGUF file in a repository, one row per quantization. Downloading a row installs that file as its own model.
struct GGUFVariantsSheet: View {
    let repo: String

    @EnvironmentObject private var models: ModelManager
    @Environment(\.dismiss) private var dismiss
    @State private var files: [GGUFFile] = []
    @State private var status: LoadStatus = .loading
    @State private var selectedProjectors: [String: String] = [:]

    enum LoadStatus: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            AdaptiveScrollView(maxContentWidth: 980) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(repo).font(.system(size: 13, weight: .semibold))
                    Text("Choose one language-model file to install. Smaller quantizations use less memory. To enable image input, install the matching mmproj vision projector after the model finishes downloading.")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    content
                }
            }
            .navigationTitle("GGUF variants")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var content: some View {
        switch status {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 30)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 10) {
                Text(message).font(.system(size: 13)).foregroundStyle(Palette.secondaryText)
                Button("Try again") { Task { await load() } }
                    .font(.system(size: 13, weight: .semibold))
            }
        case .loaded:
            ForEach(languageFiles) { file in
                fileRow(file)
            }
        }
    }

    private var languageFiles: [GGUFFile] {
        files.filter { !$0.isProjector }
    }

    private var projectorFiles: [GGUFFile] {
        files.filter(\.isProjector)
    }

    private func fileRow(_ file: GGUFFile) -> some View {
        let baseEntry = ModelDefinition.ggufEntry(repo: repo, file: file)
        let entry = models.model(id: baseEntry.id) ?? baseEntry
        let installState = models.state(for: entry)
        return GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(file.quantization)
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(.white.opacity(0.1), in: Capsule())
                    Text(file.name)
                        .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(sizeText(file))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
                Label(memoryHint(file), systemImage: "memorychip")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
                actionRow(entry: entry, file: file, state: installState)
                if case .installed = installState {
                    visionProjectorRow(for: entry)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }


    @ViewBuilder
    private func visionProjectorRow(for model: ModelDefinition) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider().overlay(.white.opacity(0.08))
            HStack(spacing: 8) {
                Image(systemName: "eye")
                Text("GGUF vision input")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if models.projectorURL(for: model) != nil {
                    Label("Ready", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.frost)
                }
            }
            if projectorFiles.isEmpty {
                Text("This repository has no mmproj file listed. Text chat still works; image input needs a matching projector file.")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Picker("Projector file", selection: projectorSelection(for: model)) {
                    ForEach(projectorFiles) { projector in
                        Text(projector.name).tag(projector.name)
                    }
                }
                .font(.system(size: 11))
                .tint(Palette.frost)

                projectorAction(for: model)
            }
        }
        .padding(.top, 2)
    }

    private func projectorSelection(for model: ModelDefinition) -> Binding<String> {
        Binding(
            get: {
                selectedProjectors[model.id]
                    ?? model.ggufProjectorFileName
                    ?? projectorFiles.first?.name
                    ?? ""
            },
            set: { selectedProjectors[model.id] = $0 }
        )
    }

    @ViewBuilder
    private func projectorAction(for model: ModelDefinition) -> some View {
        let chosenName = selectedProjectors[model.id]
            ?? model.ggufProjectorFileName
            ?? projectorFiles.first?.name
            ?? ""
        if let selected = projectorFiles.first(where: { $0.name == chosenName }) {
            switch models.projectorState(for: model) {
            case .installed:
                if model.ggufProjectorFileName == selected.name,
                   models.projectorURL(for: model) != nil {
                    Label("Projector installed · checked on first image", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.frost)
                } else {
                    Button("Replace with selected projector") {
                        models.downloadGGUFProjector(selected, repo: repo, for: model)
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
            case .downloading(let fraction):
                VStack(alignment: .leading, spacing: 7) {
                    ProgressView(value: fraction)
                        .tint(Palette.frost)
                    HStack {
                        Text("Downloading projector · \(Int(fraction * 100))%")
                            .font(.system(size: 10)).foregroundStyle(Palette.secondaryText)
                        Spacer()
                        Button("Cancel") { models.cancelProjectorDownload(for: model) }
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
            case .failed(let message):
                Text(message)
                    .font(.system(size: 10)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Retry vision setup") {
                    models.downloadGGUFProjector(selected, repo: repo, for: model)
                }
                .font(.system(size: 11, weight: .semibold))
            case .notInstalled:
                Button {
                    models.downloadGGUFProjector(selected, repo: repo, for: model)
                } label: {
                    HStack {
                        Image(systemName: "eye.badge.checkmark")
                        Text("Install vision projector")
                        Spacer()
                        Text(sizeText(selected))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(11)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func actionRow(entry: ModelDefinition, file: GGUFFile, state: InstallState) -> some View {
        switch state {
        case .notInstalled:
            Button {
                models.downloadGGUF(file, repo: repo)
            } label: {
                HStack {
                    Image(systemName: "arrow.down.circle.fill")
                    Text("Download this variant")
                    Spacer()
                }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .padding(12)
                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle())
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: fraction)
                    .tint(Palette.frost)
                    .animation(.easeOut(duration: 0.25), value: fraction)
                HStack {
                    Text("\(Int(fraction * 100))% downloaded")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Button("Cancel") { models.cancelDownload(entry) }
                        .font(.system(size: 12, weight: .semibold))
                }
            }
        case .installed:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Installed", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button(role: .destructive) {
                        models.delete(entry)
                    } label: {
                        Text("Delete").font(.system(size: 12))
                    }
                }
                if !GGUFRuntime.isInferenceAvailable {
                    Text(GGUFRuntime.unavailableReason)
                        .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Retry") { models.downloadGGUF(file, repo: repo) }
                    .font(.system(size: 12, weight: .semibold))
            }
        }
    }

    private func load() async {
        status = .loading
        do {
            files = try await GGUFRepository.files(in: repo)
            status = .loaded
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func sizeText(_ file: GGUFFile) -> String {
        file.sizeBytes > 0 ? ByteCountFormatter.string(fromByteCount: file.sizeBytes, countStyle: .file) : "Size unknown"
    }

    /// A rough memory estimate: the file, plus runtime overhead. Checked against this iPad's physical memory.
    private func memoryHint(_ file: GGUFFile) -> String {
        guard file.sizeBytes > 0 else { return "Size not reported, so memory use cannot be estimated." }
        let needGB = Double(file.sizeBytes) / 1_000_000_000 * 1.2 + 1.5
        let memoryGB = AIBooster.physicalMemoryGB
        if needGB > memoryGB * 0.75 {
            return String(format: "Likely too large: about %.1f GB needed on a %.0f GB iPad.", needGB, memoryGB)
        }
        return String(format: "About %.1f GB needed at full context, on a %.0f GB iPad.", needGB, memoryGB)
    }
}
