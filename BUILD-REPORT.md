# BLM — build and verification report

## Environment used for this work

Linux container with Swift 6.2 available for parser-only checks. **No Xcode, iOS SDK, iPad, or access to huggingface.co.** Nothing here has been compiled or run on a device.

## What was verified

| Check | Result |
|---|---|
| Swift syntax, all 38 `.swift` files (`swiftc -frontend -parse`) | Pass: 0 parse errors |
| `project.yml` parses as YAML | Pass |
| `mlx-swift-lm` API used by `InferenceEngine` (`LLMModelFactory.loadContainer(from:using:)`, `ChatSession.streamResponse(to:)`, `GenerateParameters`, `Chat.Message`, `Memory.cacheLimit`, `Memory.clearCache`, `ModelContainer`) | Checked against the upstream source on `main` |
| `HubClient.downloadSnapshot(of:revision:matching:progressHandler:)` usage | Checked against the mlx-swift-lm documentation example. Not checked against swift-huggingface source. |
| Package platform floor (iOS 17) | Checked: mlx-swift-lm declares `.iOS(.v17)` |
| Package Swift tools version | 6.2 (requires Xcode 26) |

## What was NOT verified

- **Compilation.** Type errors, missing imports, and overload mismatches are not checked. The syntax check does not do type checking.
- **Dependency resolution.** Not run. `minorVersion: 3.32.3` and the other version pins come from the upstream package manifests but have not been resolved.
- **Unit tests.** Written (`BLMTests/`), not run.
- **Model download.** Not run. No network access to Hugging Face from this environment.
- **Model load and generation.** Not run. Requires a physical iPad.
- **Memory on A16 / 6 GB.** Not measured. The fit numbers are estimates.
- **Voice.** `AVAudioApplication.requestRecordPermission()` and the Speech framework calls are unverified against the SDK.
- **Layout and animation.** Not seen on any screen. Landscape and portrait are unverified.
- **Persistence across relaunch.** Logic is written; not exercised.
- **Entitlement.** `com.apple.developer.kernel.increased-memory-limit` is included. Confirm Xcode accepts it for your provisioning profile.

## Known compile risks to look at first

1. `SpeechService`: `AVAudioApplication.requestRecordPermission()` (async form).
2. `ModelManager.runDownload`: the `progressHandler` closure signature (`@MainActor progress in`).
3. `ChatView` and `VoiceView`: captures of `@State` inside escaping closures.
4. Swift 5.10 language mode is set deliberately. Strict-concurrency warnings from the Swift 6 package are expected and are not errors.

## Starter-project changes

- Bundle identifier changed from `app.brainglass.ai` to `com.BLM.app`. Display name is BLM.
- The starter's chat was a placeholder that returned fixed replies. It has been replaced with real streaming inference. No fixed replies remain.
- The starter's Library was an empty placeholder. It now lists, searches, renames, and deletes saved conversations.
- The starter's model downloader was a basic file fetcher. It is replaced by `HubClient.downloadSnapshot`, with validation, storage checks, import, and delete.
- The starter's `AppMark` image reference had no matching asset. It now exists.
- The app icon is your supplied image, converted to opaque 1024 × 1024 RGB. See the corner note in `README.md` before release.

## Items that need macOS / Xcode or a device

Everything under "What was NOT verified". In order of priority: compile, resolve packages, run on iPad, download and load a model, confirm the one-screen generation loop, check memory use under a long conversation, then review layouts in both orientations.

## Voice bubble update (liquid bubble)

- Added `BLM/Components/Animations/LiquidBubble.swift`: Canvas-drawn liquid glass bubble with a
  harmonic-deformed squircle outline, spectral flowing light, specular highlights and rim.
  Modes: idle, listening, processing, speaking. Listening deformation is driven by
  `SpeechService.inputLevel` (microphone RMS). Speaking uses a deterministic pulse, because
  `AVSpeechSynthesizer` exposes no output level here. Metal is not used.
- `VoiceView` now uses `LiquidBubble`. `MicrophoneWaveform` (41 bars) has been removed.
- Added `BLMTests/LiquidBubbleTests.swift` (amplitude cap, return to idle).
- Syntax: tree-sitter Swift grammar, 0 parse errors in the three changed files.
- NOT verified: compilation, type checking, test results, frame rate and battery on an iPad A16.
  Those require the `ios-build.yml` workflow to run on macOS.

## Voice capture fix (CoreAudio error 2003329396)

- SpeechService now activates the audio session before reading the input format, and refuses to start
  if the format has no sample rate or channels (new `microphoneUnavailable` message).
- On a failed start the audio graph (engine, tap, request, session) is reset and the start is retried once.
- Not reproduced on a device from this environment. Verify on iPad.

## Design pass: monochrome, glass and motion

- New `Components/DesignSystem/Theme.swift`: `Palette` (black, charcoal, graphite, silver, frost) and a
  `liquidGlass(cornerRadius:)` modifier. `GlassPanel` now uses it.
- Accent options are silver, frost and graphite. Saved cyan, blue and violet values fall back to silver.
- Removed green, orange, yellow, blue and cyan UI colours (status dots, warnings, tints, copy button).
  Red is kept only for error text. The LiquidBubble ribbons remain the sole colour exception.
- `PageHeader`: title reduced to 28 pt semibold, eyebrow no longer tinted.
- Typing indicator: bounce replaced by a quiet opacity pulse. Off when Reduce Motion is on.
- Sidebar shadow reduced.
- Not done in this pass: a per-screen layout rewrite, Liquid Glass on toolbars and sheets, and
  matched-geometry transitions between screens. Not compiled or run on device.

## Document pipeline pass (on-device extraction, export)

- Extraction (`DocumentExtractor`): PDF text with page markers, OCR for pages without text (Vision,
  up to 40 pages), images read by OCR only, DOCX/DOC/RTF through NSAttributedString, HTML as text
  with tags stripped (no remote fetches), CSV with column names and row numbers, audio transcribed
  with on-device Speech recognition (up to 10 minutes), source code and data files read as text.
  Binary files are rejected. XLSX and PPTX are rejected with a clear reason.
- Long documents (`DocumentChunker`): sections keep their [Page]/[Rows] labels. The sections most
  relevant to the question are sent to the model, in document order, within a per-file budget.
- Export (`FileExporter`, `ExportSheet`): PDF (CoreText pagination), TXT, Markdown, CSV, JSON
  (validated). Each export is a new file in the temporary folder. Share sheet provides Save to Files.
- Model capabilities: Text and Document understanding only. Vision is not listed for any model.
- Not included: vision input and vision model discovery, XLSX/DOCX/PPTX writing, editing existing files.
- Not verified: compilation, DOCX/DOC import on iOS (should be checked on device), OCR accuracy, audio.

## Vision pass (MLXVLM)

Verified against the pinned mlx-swift-lm 3.32.3 source (read from the tag, not from memory):
- Product `MLXVLM` exists in this tag. Added to `project.yml` from the same package.
- `VLMModelFactory.shared.loadContainer(from:using:)` returns `ModelContainer`, the same type the LLM path uses,
  so `ChatSession` and `streamResponse(to: [Chat.Message])` are unchanged.
- `UserInput.Image.url(_:label:)` and `Chat.Message.user(_:images:)` are used for image inputs.
- VLM registry model types used for detection: qwen2_vl, qwen2_5_vl, qwen3_vl, smolvlm, gemma3, idefics3, lfm2_vl.
- Built-in vision entries use repo IDs from the same registry: Qwen2-VL-2B-Instruct-4bit, SmolVLM-Instruct-4bit.

Changes:
- `InferenceEngine.load(modelID:directory:vision:)` selects the VLM or LLM factory.
- `PromptBuilder` attaches image inputs only for vision models, and states the limit otherwise.
- Images are stored as a 1024 px JPEG in AppPaths.attachments. Missing files are skipped.
- Imported models are marked as vision when their type is a vision type AND config.json has vision_config.
- Device estimate adds 0.8 GB for vision models (estimate).
- Chat shows a notice when an image is attached to a model that cannot see it.

Not verified: compilation, dependency resolution, model loading, image input on device, memory use on iPad,
the built-in sizes and context lengths (estimates), and the Hugging Face model pages (huggingface.co is not reachable from this environment).
Not done in this pass: XLSX, PPTX, full DOCX structure, file creation for OOXML formats, and in-place file editing.

## Liquid Glass and animation pass

Implemented:
- Glass surface (`liquidGlass`): thin material, faint top specular sheen, one hairline border.
- Sidebar selection: a single indicator that slides between rows (matched geometry), spring-timed.
- Sidebar open/close: spring, and no animation under Reduce Motion or the in-app reduce setting.
- Staggered sidebar reveal: now a modifier that respects Reduce Motion.
- Composer glow: driven by TimelineView, paused when inactive or under Reduce Motion (previously looped always).
- Ambient backdrop drift: not started under Reduce Motion.
- Mic button listening state: one spring instead of a looping pulse.

Unchanged: the voice bubble core (LiquidBubble), button press style, message transitions, model progress bars.

Not verified: compilation, visual result on device, frame rate, battery.

## Model search and download pass

Implemented:
- Hugging Face search (HubSearch): MLX and GGUF sources, sorted by downloads, with a debounced query.
  Sends only the search text and format filter. Respects local-only mode.
- Results show size when the index reports file sizes; otherwise "Size unknown". Unknown sizes are never
  classified as usable.
- Runtime status: GGUF is listed but marked not runnable (no llama.cpp backend). MLX results are checked
  after download, including the architecture and vision configuration.
- Warnings: storage (free space vs. the same allowance the download check uses) and runtime memory
  (vs. the device estimate). Shown on cards and in the download panel.
- Download session on the detail page: progress with bytes, cancel, retry, and a reason when a download is not offered.
- Filters: Usable (default), Recommended, Tight Fit, Unusable, All. Applied to the library.
- Installed search results persist between launches. Unsaved search results are not kept.

Not verified: the live Hugging Face response format (huggingface.co is not reachable from this environment),
size reporting in the index, compilation, and on-device behaviour. Tests use fixed sample data.

## Full-screen fit fix

- Root content keeps a 56 pt trailing inset (Layout.assistiveTouchInset) so an AssistiveTouch button docked on the right edge does not cover the header, send, or mic controls.
- Root ZStack is clipped so the drifting backdrop cannot paint past the screen edges.
- Chat composer bottom padding raised from 16 to 24 pt to clear the home indicator.
- Not verified on device. If the right-hand black strip seen in the Voice screen persists, it comes from the LiveContainer window size, not the app layout.

## Auto screen fitter

- New `Components/Layout/AutoScreenFitter.swift`, wrapped around the root view in `App/BLMApp.swift`.
- Windows at least 760 x 560 pt fill the screen at full scale. Smaller windows lay the app out at 760 x 560
  and scale it down to fit, to a minimum of 50%, so nothing is cut off.
- Scale logic is covered by `BLMTests/AutoScreenFitterTests.swift` (not run here).


## GGUF runtime and adaptive-screen update (2026-12-05)

- Added the `LlamaSwift` package (`mattt/llama.swift` 3.x), which re-exports llama.cpp's C API and provides the upstream iOS device XCFramework.
- `InferenceEngine` now routes `.gguf` files to llama.cpp and keeps the existing MLX path for `.safetensors` repositories. GGUF uses Metal GPU layers, a conservative 2K context, a 512-token prefill batch, and greedy token selection.
- Hugging Face GGUF search results now select one complete single-file GGUF artifact (preferring common Q4 variants), download only that artifact, and validate it before installation. Split GGUF repositories and multimodal projector sidecars are intentionally not auto-downloaded.
- Imported model folders can contain one non-empty `.gguf` file. The GGUF path currently uses a generic role-labelled prompt; model-specific chat-template application and temperature sampling are not yet connected.
- Replaced the fixed 760×560 scale canvas in `AutoScreenFitter` with live scene-bound sizing. The view no longer applies `scaleEffect`, so SwiftUI can lay out against current portrait/landscape, Split View, Stage Manager and resized-window dimensions.
- Added/updated tests for live scene sizing, GGUF repository artifact selection, GGUF folder validation and role-labelled prompts.
- Updated the CI workflow to build for a generic iOS device. Simulator tests are skipped because the selected upstream llama.swift XCFramework has no iOS Simulator slice.
- **Not verified:** no Xcode/iOS SDK or iPad was available here. The Swift sources pass parser-only syntax checks and `project.yml` parses as YAML; package resolution, type-checking, compilation, tests, model downloads, inference, and on-device layout still require Xcode and a real iPad. This is a source update, not a verified IPA.
