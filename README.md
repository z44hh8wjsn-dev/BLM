# BLM — on-device AI for iPad

Native SwiftUI app for iPadOS. Replies are generated on the iPad by an MLX model that you download (or import) and keep on the device.

- Bundle ID: `com.BLM.app`
- Display name: BLM
- Deployment target: iPadOS 17.0
- Device target: iPad (iPad A16 / 6 GB RAM is the design baseline)

**Status: source complete, NOT yet compiled or run.** This project was written in an environment without Xcode. See `BUILD-REPORT.md` for exactly what has and hasn't been verified.

## Requirements

- macOS 15 or later with **Xcode 26 or later**. `mlx-swift-lm` 3.x declares Swift tools 6.2, so older Xcode versions cannot resolve it.
- An Apple Developer account for signing on a physical device.
- An iPad for real testing. The iOS Simulator cannot run MLX models reliably.
- XcodeGen, to generate the Xcode project from `project.yml`:

  ```bash
  brew install xcodegen
  ```

## Open and run

```bash
cd BLM-project
xcodegen generate          # creates BLM.xcodeproj from project.yml
open BLM.xcodeproj
```

1. Select the **BLM** target ▸ Signing & Capabilities, and choose your team.
2. Confirm **Increased Memory Limit** is present (it comes from `BLM/BLM.entitlements`).
3. Select your iPad as the run destination and press Run.
4. Xcode will resolve the Swift packages on first build. This can take several minutes.
5. In the app, choose your device and follow the built-in guided walkthrough.
6. Open **Models**, install a model marked runnable, select it, and start a chat.

The full user guide is in [Documentation/BLM-GETTING-STARTED.md](Documentation/BLM-GETTING-STARTED.md). The walkthrough can be replayed from **Settings → Getting started**.

## Architecture

```
BLM/
├── App/                 BLMApp (dependency wiring, memory-warning hook)
├── Core/
│   ├── Engine/          InferenceEngine — actor wrapping MLXLLM / MLXLMCommon
│   ├── Generation/      GenerationService (stream, stop, regenerate), PromptBuilder,
│   │                    ThinkingFilter, AppSettings, AppRouter
│   ├── Models/          ModelCatalog, ModelManager (download, import, validate, delete)
│   ├── Device/          DeviceProfile (hardware + heuristic model fit)
│   ├── Storage/         ConversationStore (atomic JSON), AppPaths
│   ├── Documents/       DocumentExtractor (PDF, TXT, Markdown)
│   └── Voice/           SpeechService (Speech + AVSpeechSynthesizer)
├── Components/          GlassPanel, AmbientBackground, AssistantOrb, MarkdownText, CodeHighlighter, Haptics
├── Features/            Root (adaptive sidebar), Home, Chat, Models, Library, AITools, Voice, Settings, Onboarding
├── Resources/           Assets.xcassets (BLM icon, AppMark, VoiceBubble, walkthrough artwork)
└── BLMTests/            Unit tests for logic that runs without a model
```

### Voice

- Voice mode uses the extracted glass sphere from the BLM app mark, with animated orbital rings, a moving glass satellite, and microphone-reactive glow.
- Auto-pause is enabled by default: after speech is detected, 1.8 seconds of silence ends listening and submits the recognized transcript. It can be switched off in the Voice screen.

### Inference

`InferenceEngine` uses the current `mlx-swift-lm` API: `LLMModelFactory.shared.loadContainer(from:using:)` for a local folder, and `ChatSession.streamResponse(to:)` for streaming. Each turn sends the full (budget-trimmed) transcript, so the stored conversation is always the source of truth. Only one model is resident at a time. Switching models unloads the previous one first, and a system memory warning unloads the model when no reply is in progress.

### Models

- **Downloads** use `HubClient.downloadSnapshot` from `swift-huggingface`, restricted to `*.safetensors`, JSON, and tokenizer files. Files are copied into `Application Support/BLM/Models/<id>/`, which is excluded from iCloud backup.
- **Validation** checks MLX folders for `config.json`, a tokenizer, `.safetensors` weights, and a supported `model_type`. GGUF weights are downloaded as individual `.gguf` files through the GGUF variants sheet and run using the bundled llama.cpp runtime.
- **Import** takes a folder from Files through a security-scoped picker, validates it, and copies it into app storage.
- **Storage check**: a download is refused before it starts if free space is clearly insufficient.

### GGUF inference and vision

- **Text generation** runs GGUF files through the `LlamaSwift` package, which wraps llama.cpp and its precompiled iOS-device XCFramework.
- **Vision** uses llama.cpp `libmtmd`; install the matching `mmproj` file from the same Hugging Face repository after installing the language-model file. The engine checks that the loaded projector actually exposes vision before processing images.
- GGUF generation is routed through the same Chat transcript and streaming UI as MLX. Agent completions can also use the selected GGUF model.
- The package does not ship an iOS Simulator binary slice. The app target is built for iOS devices; simulator logic tests do not link the runtime.
- Memory limits remain conservative (4K context on devices under 8 GB RAM). Actual model fit depends on architecture, quantization, image size, context length and other apps running.

### Recommendations

`DeviceProfile` estimates runtime memory as `download size × 1.2 + 0.5 GB KV allowance + 1.2 GB system/app`. A model is *comfortable* at 60% of physical RAM, *tight* up to 80%, and not recommended above that. These are heuristics, not measurements, and the UI labels them that way.

## Known limitations

| Area | Status |
|---|---|
| Vision / image understanding | MLX vision models use their supported `vision_config`; GGUF vision models need a matching `mmproj` GGUF installed beside the language model. Upstream `libmtmd` is experimental, so compatibility varies. |
| Pause / resume downloads | **Not implemented.** Cancel and retry are supported. Partial-download resume depends on the Hub client; not verified. |
| Syntax highlighting | Keyword-based highlighter for common languages. Not a full lexer. |
| Scanned PDFs | Rejected with a message. No OCR. |
| Speech recognition | Uses Apple's on-device recognition when the language supports it. Otherwise Apple may process audio on its servers, and the app says so. |
| Context length | History is trimmed by character budget (default 6,000). Full context-window management is not implemented. |
| Model catalog | Repository IDs are taken from the starter project and from `mlx-swift-lm`'s registry. Confirm each repo exists on Hugging Face before release. |
| iPad layout | Written for landscape and portrait with `NavigationSplitView`. Not yet checked visually on device. |

## Privacy

- Replies, conversations, and attached documents are processed on the device.
- The only network use is downloading a model from `huggingface.co` (blocked in Local-only mode) and, when on-device speech recognition is unavailable, Apple's speech service.
- The app has no analytics, accounts, or API keys.

## Motion and Liquid Glass

BLM uses a shared fade-through and soft-reveal motion system across navigation, setup, Home, Models, AI Tools, Agent, Voice and Library. The effects use native SwiftUI transitions and springs, and respect Reduce Motion. See `DESIGN-ANIMATIONS.md` and the [Voice Orb animation preview](Design-Previews/BLM-Voice-Orb-Animation.mp4).

## First-run walkthrough

The initial device selection now opens a six-page guided tour covering model fit and downloads, chat and file attachments, voice permissions and silence auto-pause, Agent Mode roles, and local data handling. A Home checklist tracks the first installed-and-selected model and the first user chat. The tour can be reopened from Settings at any time. Original walkthrough artwork is stored in the app asset catalog; it is used by the actual onboarding UI rather than being archive padding.

See [Documentation/CI-AND-ARCHITECTURE-GUARDRAILS.md](Documentation/CI-AND-ARCHITECTURE-GUARDRAILS.md) before changing app architecture or adding dependencies.


## 2.0.0 preview

This update adds MetricKit crash diagnostics, a full-canvas iPad diagnostics page, local extraction of DOCX/XLSX/PPTX text, a text-only fallback for unknown extensions, stronger multimodal image-analysis instructions, bounded in-app AI controls, automatic model offload/reload, and a screen-awake option while AI tasks run.

The Office reader extracts document text only; it does not reconstruct complex layout, embedded media, formulas, charts or animations. Unsupported binary files still need to be converted to a supported format.
