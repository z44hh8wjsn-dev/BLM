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

- **Downloads** use `HubClient.downloadSnapshot` from `swift-huggingface`, restricted to `*.safetensors`, JSON, and tokenizer files. Files are copied into `Application Support/BLM/Models/<id>/`, which is excluded from iCloud backup.
- **Validation** checks for `config.json`, a tokenizer, and `.safetensors` weights. It also checks `model_type` against the architectures this build supports. GGUF folders are rejected with a clear message.
- **Import** takes a folder from Files through a security-scoped picker, validates it, and copies it into app storage.
- **Storage check**: a download is refused before it starts if free space is clearly insufficient.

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
| iPad layout | Written for landscape and portrait with `NavigationSplitView`. Not yet checked visually on device. |

## Privacy

- Replies, conversations, and attached documents are processed on the device.
- The only network use is downloading a model from `huggingface.co` (blocked in Local-only mode) and, when on-device speech recognition is unavailable, Apple's speech service.
- The app has no analytics, accounts, or API keys.
