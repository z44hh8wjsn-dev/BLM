import SwiftUI
import UniformTypeIdentifiers

struct ModelsView: View {
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var settings: AppSettings
    @State private var device = DeviceProfile.current()
    @State private var query = ""
    @State private var showImporter = false
    @State private var importError: String?
    @State private var pendingDelete: ModelDefinition?

    private var filtered: [ModelDefinition] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return models.models }
        return models.models.filter {
            $0.name.localizedCaseInsensitiveContains(needle)
                || $0.publisher.localizedCaseInsensitiveContains(needle)
                || $0.parameterCount.localizedCaseInsensitiveContains(needle)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PageHeader(eyebrow: "Local model library", title: "Models",
                               subtitle: "Downloads come from Hugging Face. Once installed, models run fully offline.")
                    recommendations
                    searchAndImport
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("AVAILABLE MODELS").font(.system(size: 10, weight: .bold)).tracking(1.7)
                                .foregroundStyle(.white.opacity(0.42))
                            Spacer()
                            Text("\(models.installedIDs.count) INSTALLED")
                                .font(.system(size: 9, weight: .bold)).foregroundStyle(settings.accent.color)
                        }
                        if filtered.isEmpty {
                            Text("No models match “\(query)”.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.45))
                        }
                        ForEach(filtered) { model in
                            modelCard(model)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                    }
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: filtered.map(\.id))
                    Text("Model sizes are estimates until a download completes. Check each model’s license on its page before use.")
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
                }
                .padding(28)
            }
            .navigationDestination(for: ModelDefinition.self) { model in
                ModelDetailView(modelID: model.id)
            }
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
        }
    }

    private var recommendations: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "cpu").font(.system(size: 20)).foregroundStyle(settings.accent.color)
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
                            .frame(width: 118, alignment: .leading)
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

    private var searchAndImport: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.4))
                TextField("Search models", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            .padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            Button { showImporter = true } label: {
                Label("Import folder", systemImage: "folder.badge.plus")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private func modelCard(_ model: ModelDefinition) -> some View {
        GlassPanel {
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
                        badge("IN USE", color: settings.accent.color)
                    }
                }
                Text(model.summary).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                HStack(spacing: 7) {
                    chip(model.parameterCount)
                    chip(model.quantization)
                    chip(model.sizeLabel)
                    chip(fitLabel(model))
                    if !model.isBuiltIn { chip("Imported") }
                }
                actions(model)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func actions(_ model: ModelDefinition) -> some View {
        switch models.state(for: model) {
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: fraction)
                    .tint(settings.accent.color)
                    .animation(.easeOut(duration: 0.2), value: fraction)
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
                .disabled(models.selectedModelID == model.id)
                .buttonStyle(PressableButtonStyle())
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message).font(.system(size: 11)).foregroundStyle(.red.opacity(0.9))
                if model.repo != nil {
                    Button { models.download(model) } label: {
                        Label("Retry download", systemImage: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                    }
                }
            }
        case .notInstalled:
            if model.repo != nil {
                Button { models.download(model) } label: {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("Download model")
                        Spacer()
                        Text(model.sizeLabel).foregroundStyle(.white.opacity(0.55))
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

    private func fitLabel(_ model: ModelDefinition) -> String {
        device.fit(for: model).label
    }

    private func chip(_ value: String) -> some View {
        Text(value).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.62))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.white.opacity(0.07), in: Capsule())
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 8, weight: .heavy)).tracking(1)
            .foregroundStyle(color).padding(.horizontal, 8).padding(.vertical, 5)
            .background(color.opacity(0.14), in: Capsule())
    }
}
