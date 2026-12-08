import SwiftUI

/// BLM AI Booster dashboard. Every number is measured by MLX or read from the system. Nothing is estimated.
struct AIBoosterView: View {
    @EnvironmentObject private var booster: AIBooster
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var generation: GenerationService

    /// The decision uses the selected model's real file size and MLX's measured active memory.
    private var current: BoosterDecision {
        booster.decision(modelGB: models.selectedModel?.downloadSizeGB,
                         mlxActiveBytes: generation.lastMLXActiveBytes)
    }

    var body: some View {
        AdaptiveScrollView(maxContentWidth: 1120) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(eyebrow: "Performance", title: "AI Booster",
                           subtitle: "Measured on this iPad. The booster changes memory use and context size. It does not change how fast a model runs.")
                controlsPanel
                modePanel
                measurementPanel
                systemPanel
                resetPanel
            }
        }
    }

    private var controlsPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: $booster.isEnabled) {
                    Text("Booster").font(.system(size: 15, weight: .semibold))
                }
                Toggle(isOn: $booster.automatic) {
                    Text("Automatic adjustment").font(.system(size: 14))
                }
                .disabled(!booster.isEnabled)
                row("Requested", current.requested.title)
                row("Applied", current.mode.title)
                row("Selected model size (file list)",
                    models.selectedModel.map { $0.sizeKnown ? $0.sizeLabel : "Not reported" } ?? "No model selected")
                row("Estimated model memory (estimate)",
                    models.selectedModel.map { $0.sizeKnown ? String(format: "~%.1f GB", AIBooster.estimatedGB($0.downloadSizeGB)) : "Unknown" } ?? "—")
                row("MLX active memory (measured)",
                    generation.lastMLXActiveBytes > 0
                        ? ByteCountFormatter.string(fromByteCount: Int64(generation.lastMLXActiveBytes), countStyle: .memory)
                        : "Not measured yet")
                Text(current.reason)
                    .font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                row("MLX models", "Apple MLX runtime")
                row("GGUF models", GGUFRuntime.isInferenceAvailable ? "llama.cpp runtime linked" : "Runtime unavailable")
                row("GGUF vision", GGUFRuntime.isVisionAvailable ? "libmtmd available · matching mmproj required" : "Vision runtime unavailable")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var modePanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Mode", selection: $booster.mode) {
                    ForEach(BoosterMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!booster.isEnabled || booster.automatic)
                Text(booster.mode.summary)
                    .font(.system(size: 13)).foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                row("Context budget now",
                    "\(Int(Double(settings.contextBudget) * current.mode.contextScale)) characters")
                row("MLX cache limit", "\(current.cacheLimitBytes / (1024 * 1024)) MB")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var measurementPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                Text("Measured replies (MLX)").font(.system(size: 14, weight: .semibold))
                row("Last reply", booster.runs.last.map { String(format: "%.1f tokens/s", $0.tokensPerSecond) } ?? "No replies yet")
                row("Average", booster.averageTokensPerSecond.map { String(format: "%.1f tokens/s", $0) } ?? "No replies yet")
                row("Last reply tokens", booster.runs.last.map { "\($0.tokens)" } ?? "—")
                row("Prompt processing", booster.runs.last.map { String(format: "%.2f s", $0.promptSeconds) } ?? "—")
                row("Replies measured", "\(booster.runs.count)")
                Text("Token counts and times come from MLX's completion report for each reply. Interrupted replies are not measured, and model loading is excluded.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var systemPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                Text("This iPad (system values)").font(.system(size: 14, weight: .semibold))
                row("Physical memory", String(format: "%.1f GB", AIBooster.physicalMemoryGB))
                row("Thermal state", AIBooster.thermalDescription)
                row("Acceleration", "Metal, through MLX. Not measured by this app.")
                Text("MLX uses Metal on supported hardware. This app does not check that per reply, so it does not claim GPU use.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var resetPanel: some View {
        GlassPanel {
            VStack(spacing: 12) {
                Button {
                    booster.clearMeasurements()
                    Haptics.tap()
                } label: {
                    Label("Clear measurements", systemImage: "eraser")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.roundedRectangle(radius: 14))
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        booster.resetSettings()
                    }
                    Haptics.tap()
                } label: {
                    Label("Reset booster settings", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.roundedRectangle(radius: 14))
            }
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
