# BLM — on-device AI for iPad

Native SwiftUI app for iPadOS. Replies are generated on the iPad by an MLX or GGUF model that you download (or import) and keep on the device. MLX uses mlx-swift-lm; GGUF uses llama.cpp through the LlamaSwift package.

- Bundle ID: `com.BLM.app`
- Display name: BLM
- Deployment target: iPadOS 17.0
- Device target: iPad (iPad A16 / 6 GB RAM is the design baseline)

**Status: source updated, NOT yet compiled or run.** This project was edited in an environment without Xcode. See `BUILD-REPORT.md` for exactly what has and hasn't been verified.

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
5. In the app: **Models ▸ Download** on *Llama 3.2 1B* (about 0.7 GB), then **Use model**, then **Chat**.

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
├── Features/            Root (adaptive sidebar), Home, Chat, Models, Library, AITools, Voice, Settings
├── Resources/           Assets.xcassets (BLM icon, AppMark, AccentColor)
└── BLMTests/            Unit tests for logic that runs without a model
```

### Inference

`InferenceEngine` uses the current `mlx-swift-lm` API: `LLMModelFactory.shared.loadContainer(from:using:)` for a local folder, and `ChatSession.streamResponse(to:)` for streaming. Each turn sends the full (budget-trimmed) transcript, so the stored conversation is always the source of truth. Only one model is resident at a time. Switching models unloads the previous one first, and a system memory warning unloads the model when no reply is in progress.

### Models

- **MLX downloads** use `HubClient.downloadSnapshot` from `swift-huggingface`, restricted to `*.safetensors`, JSON, and tokenizer files.
- **GGUF downloads** select one complete `.gguf` artifact from the Hugging Face repository (preferring common Q4 quantizations) and download only that file. Split GGUF repositories and vision projector sidecars are not selected automatically.
- **Validation** checks MLX config/tokenizer/weights or one non-empty GGUF file.
- **Inference** routes MLX folders to mlx-swift-lm and GGUF files to llama.cpp with Metal layers enabled. GGUF generation currently uses a conservative generic role-labelled prompt and greedy token selection; model-specific chat-template application and temperature sampling are not yet wired.
- **Import** takes a folder from Files through a security-scoped picker, validates it, and copies it into app storage. A GGUF import folder must contain exactly one `.gguf` file.
- **Storage check**: a download is refused before it starts if free space is clearly insufficient.

### Using a Hugging Face GGUF model

1. Open **Models** and choose **GGUF**.
2. Search for a model or publisher. Open a result to inspect the selected file and estimated memory use.
3. BLM chooses one complete file, preferring a common Q4 quantization when available. Tap **Download model**.
4. After installation, tap **Use for chat** and open Chat.

The current GGUF path is for single-file text models. It does not automatically fetch split shards or `mmproj` sidecars. A model may still be too large for the iPad's available memory even if its file downloads successfully.

### Recommendations

`DeviceProfile` estimates runtime memory as `download size × 1.2 + 0.5 GB KV allowance + 1.2 GB system/app`. A model is *comfortable* at 60% of physical RAM, *tight* up to 80%, and not recommended above that. These are heuristics, not measurements, and the UI labels them that way.

## Known limitations

| Area | Status |
|---|---|
| Vision / image understanding | **Not implemented.** Needs `MLXVLM` plus a vision model and an image picker. The UI does not offer image attachments. |
| Pause / resume downloads | **Not implemented.** Cancel and retry are supported. Partial-download resume depends on the Hub client; not verified. |
| Syntax highlighting | Keyword-based highlighter for common languages. Not a full lexer. |
| Scanned PDFs | Rejected with a message. No OCR. |
| Speech recognition | Uses Apple's on-device recognition when the language supports it. Otherwise Apple may process audio on its servers, and the app says so. |
| Context length | History is trimmed by character budget (default 6,000). Full context-window management is not implemented. |
| Model catalog | Repository IDs are taken from the starter project and from `mlx-swift-lm`'s registry. Confirm each repo exists on Hugging Face before release. |
| iPad layout | Root fitting no longer scales a fixed 760×560 canvas. It fills the live scene bounds so SwiftUI can adapt to rotation, Split View, Stage Manager and resized windows. Still requires on-device visual verification. |
| GGUF | Single-file GGUF text models are routed through llama.cpp. Multimodal GGUF, split-file downloads, model-specific chat templates and sampling controls are not yet implemented. |

## Privacy

- Replies, conversations, and attached documents are processed on the device.
- The only network use is downloading a model from `huggingface.co` (blocked in Local-only mode) and, when on-device speech recognition is unavailable, Apple's speech service.
- The app has no analytics, accounts, or API keys.
