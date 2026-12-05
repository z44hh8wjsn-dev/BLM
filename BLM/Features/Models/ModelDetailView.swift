import SwiftUI

struct ModelDetailView: View {
    let modelID: String
    /// Used for search results, which are not in the library until their download starts.
    var fallback: ModelDefinition? = nil

    @EnvironmentObject private var models: ModelManager
    @State private var device = DeviceProfile.current()
    @State private var diskBytes: Int64 = 0

    private var model: ModelDefinition? { models.model(id: modelID) ?? fallback }

    var body: some View {
        Group {
            if let model {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header(model)
                        downloadSession(model)
                        specs(model)
                        licensePanel(model)
                        if let link = model.huggingFaceURL {
                            Link(destination: link) {
                                Label("View on Hugging Face", systemImage: "arrow.up.right.square")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .liquidGlass(cornerRadius: 14)
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                        actionButtons(model)
                    }
                    .padding(28)
                    .animation(.spring(response: 0.38, dampingFraction: 0.86), value: models.state(for: model))
                }
                .onAppear { diskBytes = models.diskBytes(for: model) }
                .onChange(of: models.state(for: model)) { _, _ in diskBytes = models.diskBytes(for: model) }
            } else {
                ContentUnavailableView("Model removed", systemImage: "questionmark.square.dashed")
            }
        }
        .navigationTitle(model?.name ?? "Model")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sections

    private func header(_ model: ModelDefinition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.publisher.uppercased())
                .font(.system(size: 11, weight: .semibold)).tracking(1.4)
                .foregroundStyle(Palette.silver)
            Text(model.name).font(.system(size: 28, weight: .semibold))
            Text(model.summary).font(.system(size: 14)).foregroundStyle(Palette.secondaryText)
        }
    }

    /// The download session: progress, cancel and retry, or the reason a download is not offered.
    @ViewBuilder
    private func downloadSession(_ model: ModelDefinition) -> some View {
        switch models.state(for: model) {
        case .downloading(let fraction):
            GlassPanel {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Downloading").font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text("\(Int(fraction * 100))%")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    }
                    ProgressView(value: fraction)
                        .tint(Palette.frost)
                        .animation(.easeOut(duration: 0.25), value: fraction)
                    HStack {
                        Text(transferText(model, fraction: fraction))
                            .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                        Spacer()
                        Button("Cancel") { models.cancelDownload(model) }
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        case .failed(let message):
            GlassPanel {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Download stopped", systemImage: "exclamationmark.circle")
                        .font(.system(size: 14, weight: .semibold))
                    Text(message).font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.repo != nil, case .ready = model.runtimeStatus {
                        retryButton(model)
                    } else if model.repo != nil, case .checkAfterDownload = model.runtimeStatus {
                        retryButton(model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        case .notInstalled:
            notInstalledSession(model)
        case .installed:
            EmptyView()
        }
    }

    @ViewBuilder
    private func notInstalledSession(_ model: ModelDefinition) -> some View {
        let warnings = [device.storageWarning(for: model), device.memoryWarning(for: model)].compactMap { $0 }
        switch model.runtimeStatus {
        case .unsupported(let reason):
            GlassPanel {
                Label(reason, systemImage: "info.circle")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .ready, .checkAfterDownload:
            if model.repo != nil {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Before you download").font(.system(size: 14, weight: .semibold))
                        ForEach(warnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle")
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if model.modelType.isEmpty {
                            Text("Compatibility is checked after the files arrive.")
                                .font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                        }
                        retryButton(model, title: "Download model")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func retryButton(_ model: ModelDefinition, title: String = "Retry download") -> some View {
        Button { models.download(model) } label: {
            Label(title, systemImage: "arrow.down.circle.fill")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 13)
                .liquidGlass(cornerRadius: 14)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func specs(_ model: ModelDefinition) -> some View {
        GlassPanel {
            VStack(spacing: 14) {
                row("Developer", model.publisher)
                row("Format", model.sourceFormat ?? "MLX")
                if let filename = model.artifactFilename {
                    row("Hugging Face file", filename)
                }
                row("Architecture", model.modelType.isEmpty ? "Checked after download" : model.modelType)
                row("Parameters", model.parameterCount)
                row("Capabilities", model.capabilityLabels.joined(separator: " · "))
                row("Quantization", model.quantization)
                row("Download size", model.sizeKnown ? model.sizeLabel : "Unknown until downloaded")
                row("On-device size", ByteCountFormatter.string(fromByteCount: diskBytes, countStyle: .file))
                row("Context length", model.contextLength > 0
                    ? "\(model.contextLength.formatted()) tokens (model maximum)"
                    : "Unknown until downloaded")
                row("Vision", model.supportsVision ? "Yes" : "No")
                row("Estimated runtime memory", model.sizeKnown
                    ? String(format: "~%.1f GB", device.peakEstimateGB(for: model))
                    : "Unknown until downloaded")
                row("Compatibility", "\(device.fit(for: model).label) on \(device.machineIdentifier)")
                row("Status", statusText(model))
            }
        }
    }

    private func licensePanel(_ model: ModelDefinition) -> some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                Text("License").font(.system(size: 13, weight: .semibold))
                Text(model.licenseName).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                if let url = model.licenseURL.flatMap(URL.init(string:)) {
                    Link("Read the license", destination: url).font(.system(size: 12, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func actionButtons(_ model: ModelDefinition) -> some View {
        if models.isInstalled(model) {
            Button {
                models.selectedModelID = model.id
                Haptics.success()
            } label: {
                Text(models.selectedModelID == model.id ? "Selected for chat" : "Use for chat")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Palette.frost, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(models.selectedModelID == model.id)
            .buttonStyle(PressableButtonStyle())
        }
    }

    // MARK: - Helpers

    private func transferText(_ model: ModelDefinition, fraction: Double) -> String {
        guard model.sizeKnown else { return "Size unknown" }
        let total = Int64(model.downloadSizeGB * 1_000_000_000)
        let done = Int64(Double(total) * fraction)
        return "\(ByteCountFormatter.string(fromByteCount: done, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
    }

    private func statusText(_ model: ModelDefinition) -> String {
        switch models.state(for: model) {
        case .notInstalled: return "Not installed"
        case .downloading(let fraction): return "Downloading \(Int(fraction * 100))%"
        case .installed: return models.selectedModelID == model.id ? "Installed · selected" : "Installed"
        case .failed(let message): return message
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 16)
            Text(value).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.trailing)
        }
    }
}
