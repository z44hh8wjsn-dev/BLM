import SwiftUI

/// Lists every GGUF file in a repository, one row per quantization. Downloading a row installs that file as its own model.
struct GGUFVariantsSheet: View {
    let repo: String

    @EnvironmentObject private var models: ModelManager
    @Environment(\.dismiss) private var dismiss
    @State private var files: [GGUFFile] = []
    @State private var status: LoadStatus = .loading

    enum LoadStatus: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(repo).font(.system(size: 13, weight: .semibold))
                    Text("Each file is a quantization of the same model. Smaller files need less memory and lose more quality. Download one file to install it.")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    content
                }
                .padding(24)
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
        .presentationBackground(.ultraThinMaterial)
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
            ForEach(files) { file in
                fileRow(file)
            }
        }
    }

    private func fileRow(_ file: GGUFFile) -> some View {
        let entry = ModelDefinition.ggufEntry(repo: repo, file: file)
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
                if file.isProjector {
                    Label("Vision projector. Pair it with a matching vision-language model for image input.", systemImage: "eye")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Label(memoryHint(file), systemImage: "memorychip")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
                actionRow(entry: entry, file: file, state: models.state(for: entry))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
