import SwiftUI

struct ModelDetailView: View {
    let modelID: String
    @EnvironmentObject private var models: ModelManager
    @State private var device = DeviceProfile.current()
    @State private var diskBytes: Int64 = 0

    private var model: ModelDefinition? { models.model(id: modelID) }

    var body: some View {
        Group {
            if let model {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(model.publisher.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.6)
                                .foregroundStyle(.tint)
                            Text(model.name).font(.system(size: 28, weight: .bold, design: .rounded))
                            Text(model.summary).font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                        }
                        GlassPanel {
                            VStack(spacing: 14) {
                                row("Developer", model.publisher)
                                row("Architecture", model.modelType)
                                row("Parameters", model.parameterCount)
                                row("Capabilities", model.capabilityLabels.joined(separator: " · "))
                                row("Quantization", model.quantization)
                                row("Download size", model.sizeLabel)
                                row("On-device size", ByteCountFormatter.string(fromByteCount: diskBytes, countStyle: .file))
                                row("Context length", "\(model.contextLength.formatted()) tokens (model maximum; BLM sends a shorter history)")
                                row("Vision", model.supportsVision ? "Yes" : "No")
                                row("Estimated runtime memory", String(format: "~%.1f GB", device.peakEstimateGB(for: model)))
                                row("Compatibility", "\(device.fit(for: model).label) on \(device.machineIdentifier)")
                                row("Status", statusText(model))
                            }
                        }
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
                        if let link = model.huggingFaceURL {
                            Link(destination: link) {
                                Label("View on Hugging Face", systemImage: "arrow.up.right.square")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            }
                        }
                        actionButtons(model)
                    }
                    .padding(28)
                }
                .onAppear { diskBytes = models.diskBytes(for: model) }
            } else {
                ContentUnavailableView("Model removed", systemImage: "questionmark.square.dashed")
            }
        }
        .navigationTitle(model?.name ?? "Model")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statusText(_ model: ModelDefinition) -> String {
        switch models.state(for: model) {
        case .notInstalled: return "Not installed"
        case .downloading(let fraction): return "Downloading \(Int(fraction * 100))%"
        case .installed: return models.selectedModelID == model.id ? "Installed · selected" : "Installed"
        case .failed(let message): return message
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
                    .background(.tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(models.selectedModelID == model.id)
            .buttonStyle(PressableButtonStyle())
        } else if model.repo != nil {
            Button { models.download(model) } label: {
                Text("Download model").font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(.tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle())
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
