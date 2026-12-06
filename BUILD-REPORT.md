# BLM — build and verification report

## Current GGUF and vision integration (2026-12-06)

The earlier sections below document previous checkpoints and are historical where they say that GGUF is not linked. The current source now declares `LlamaSwift` (minimum 3.1.1) on the **app target** and routes GGUF generation through `Core/Engine/LlamaEngine.swift`.

- GGUF chat: model load, native chat-template formatting, tokenization, Metal layer offload, sampling, streamed UTF-8-safe token pieces, cancellation, and unload are implemented in the llama.cpp boundary.
- Agent Mode: `GenerationService` sends GGUF Leader/Builder completions to the same engine while keeping the orchestrator on plain Swift strings.
- GGUF downloads: language-model GGUF files remain distinct from `mmproj` projector files. The model detail can install a selected projector beside the GGUF; download, progress, cancel, header/size validation, and persisted projector selection are wired.
- Vision: `PromptBuilder` passes saved image attachment URLs only when the selected GGUF has a projector installed. `LlamaEngine` builds image bitmaps, inserts llama.cpp's media marker into the chat template, tokenizes through `libmtmd`, evaluates multimodal prompt chunks and streams the answer. It checks `mtmd_support_vision` at load time and returns a clear error for a mismatched or text-only projector.
- CI constraints: `LlamaSwift` is declared only on the BLM app target. The BLMTests logic-test target intentionally does not link it. The protected `.github/workflows/ios-build.yml` is unchanged.
- Package platform note: the current upstream XCFramework has an iOS-device slice but no iOS Simulator slice; CI's app build uses `generic/platform=iOS`. The simulator test bundle is the host-free logic target and does not link BLM.
- Safety note: the llama.cpp `libmtmd` API is upstream-marked experimental. Actual architecture/projector compatibility still requires physical-device testing.

**Verification limit:** this Linux environment has Swift syntax parsing but no Xcode/iOS SDK, so it cannot type-check the app against the binary XCFramework, resolve packages through Xcode, run XCTest, load a GGUF, or validate image inference on the iPad. Those checks are still required on the CI runner and a physical iPad before claiming the runtime works end-to-end.

## Environment used for this work

Linux container with Swift 6.2.1. **No Xcode, Apple iOS SDK, iOS Simulator, iPad, or access to huggingface.co.** Swift source can be syntax-parsed here, but SwiftUI type-checking, app compilation, and device execution cannot be performed.

## What was verified

| Check | Result |
|---|---|
| Swift syntax, app and test `.swift` files (`swiftc -frontend -parse`) | Pass: 0 parse errors |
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

## Agent mode, attach menu, start screen

Implemented:
- Sidebar: sections sorted A to Z. New "Agent" entry (Core/Generation/AppRouter.swift, Features/Root/RootView.swift).
- Agent setup (Core/Agent/AgentSettings.swift, Features/Agent/AgentView.swift): on/off toggle, team editor,
  and validation. A valid team needs at least two installed models, one Leader and one or more Builders.
  Roles and the toggle are stored in UserDefaults.
- Mention button above the chat bar, shown only when agent mode is on. Menu lists @everyone and one
  @handle per installed model. Selecting one inserts the token into the draft.
- A message containing a mention of an installed model is sent with that model selected. This changes
  the global selected model.
- "+" button opens a Liquid Glass menu with Photos (through `PhotoPickerSheet` backed by
  `PHPickerViewController`) and Files. Selected photos pass through the existing extraction pipeline.
- Start screen: plain icon rows, matching the reference screenshot.

Not implemented:
- Camera, Plugins and Think harder from the reference menu. They have no backing feature in this app.
- Multi-model collaboration was later implemented in Agent Chat: the Leader plans and reviews while Builders
  execute assigned tasks in sequence. MLX message construction stays inside `GenerationService.swift`.
- @everyone has no effect beyond the menu entry.

Not verified: Xcode compilation, on-device layout, and the photo picker flow. See the current
Getting Started and CI guardrail guides for the source tree's supported paths and runtime limitations.

## Auto screen fitter, rebuilt

- Removed the 56 pt trailing inset from RootView. It left a dark band on the right edge of the screen.
- AutoScreenFitter chooses the design size by orientation: landscape 1180 x 820, portrait 820 x 1180.
- When the window is at least the design size, content is laid out at the window's full size and fills it.
- When the window is smaller, content is laid out at window size divided by the uniform scale, then scaled
  down, so it still fills the window exactly. Scale is clamped at 50%.
- Fonts and fixed element sizes do not grow above their design values. Layout fills the window, but text does not enlarge.
- Not verified on device.

## Search all Hugging Face models, with warnings

- Models screen: new "Hugging Face" source searches every model on the Hub (no library filter). MLX and GGUF tabs remain.
- Sort: Downloads, Likes, or Recently updated. An empty query lists the top results.
- Results are classified as MLX, GGUF, or Other. Other (for example transformers or safetensors without MLX) is listed but cannot run in this app.
- Warnings on each card (ModelWarnings):
  - Blocking: not a chat model, runtime unsupported, or memory likely too large.
  - Caution: memory tight, or not enough free storage.
  - Info: size not reported, compatibility confirmed after download, or gated access.
- Downloads with caution or blocking warnings ask the user to confirm first ("Download anyway").
- Model detail page still starts downloads directly, without this confirmation (not yet changed).
- Not verified: the live Hub response format, and on-device behaviour. Tests cover parsing and warning rules and have not been run.

## Start screen, composer, image analysis, thinking dots

- Start screen: greeting "What can I help with?" with a sparkle mark, and horizontal suggestion pills
  above the input (Components/... ChatView emptyState and suggestionPill).
- Composer: glass pill with +, text field, mic and send. The ring around the composer is removed.
- Edge glow: black-and-white glow along the bottom and top edges (Components/Animations/EdgeGlow.swift).
  It drifts slowly and stops under Reduce Motion.
- Image analysis on attach: Vision's on-device classifier (VNClassifyImageRequest) labels each image
  (confidence 0.2 or more, up to six labels). Labels show on the chip and go into the prompt as
  "Detected in the picture (on-device classifier, may be wrong)".
- Status while attaching: "Analyzing <file>" for images, "Reading <file>" for documents.
- Sending an image: the reply placeholder shows "Analyzing image" with wave dots until the first token.
- Thinking: Gemini-style wave dots (Components/Animations/WaveDots.swift) placed in front of "Thinking".
  "Writing" is removed. While text streams, only the dots show.
- Attach menu: round Photos and Files tiles in a glass panel.

Not verified: compilation, on-device layout, the glow appearance, classifier label quality and speed.

## App icon

- Replaced BLM/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png with the supplied icon,
  resized to 1024 x 1024 RGB with no alpha channel (required by the App Store).
- Contents.json unchanged: one universal iOS entry.
- Not verified: how the icon renders in Xcode and on the Home Screen.

## GGUF engine foundation (llama.cpp), not yet linked

Done:
- Core/Engine/LlamaEngine.swift: actor wrapping llama.cpp's C API. Loads a GGUF file, applies the model's
  own chat template, tokenizes, decodes, samples (top-p, temperature, random-seed distribution), and streams
  UTF-8-safe text pieces. Supports cancellation and frees the context and model on unload. It clears the
  KV cache at the start of each reply.
- Every C function it calls was checked against include/llama.h at commit 2ed8d0971bdc7b488dd58d21fd6ce1a0dc2b5737.
- The whole file is inside `#if canImport(llama)`, so it compiles to nothing until the llama framework is linked.
  The current build is unaffected.

Not done (blockers):
- The llama framework is not in the project. Upstream builds it with build-xcframework.sh, which needs macOS,
  Xcode and the iOS SDKs. That cannot run in this environment. The next step is a macOS CI job that builds the
  iOS xcframework from the pinned commit, then a binaryTarget in project.yml.
- Nothing in this engine has been compiled or run, and no model has been loaded.
- The app does not expose GGUF yet: runtimeStatus still marks GGUF as unsupported.
- Model downloads for GGUF variants, the vision path (llama.cpp's mtmd build), the AI Booster, the
  first-launch device setup and the adaptive layouts are not started.
- Metal offload is requested through n_gpu_layers. Nothing reports Metal as active until it is measured.

## llama.xcframework CI job

- `.github/workflows/llama-xcframework.yml` (manual trigger). On macos-26, it checks out llama.cpp at the
  pinned commit, runs `build-xcframework.sh ios-device ios-sim`, zips build-apple/llama.xcframework, and uploads
  the zip with its SHA-256 checksum as an artifact.
- Not run. It needs a manual trigger on GitHub, and the first run will show whether the upstream script works on the runner.
- Linking into the app still needs a binaryTarget in project.yml that points at the artifact. That step waits on a successful run.

## Phases 1 to 4 (this pass)

Phase 1, first-launch setup: DeviceSetupView (iPad / iPhone cards, animated selection, Continue disabled until
a choice is made) and OnboardingState (choice and completion saved in UserDefaults). BLMApp shows setup until
completed. Settings > Setup > "Show device setup again" resets it. Layout uses GeometryReader and ViewThatFits,
with no fixed screen sizes. Design reference: the uploaded setup screenshot was not in the upload, so the layout
follows the written spec.

Phase 2, GGUF: GGUFRepository lists .gguf files from the Hub with sizes and quantizations, and marks mmproj
projectors. GGUFVariantsSheet shows each quantization with download, progress, cancel, install, delete and
memory hints. GGUFDownloader downloads with progress and keeps resume data on cancel. Downloads are validated
by the GGUF magic bytes. GGUFRuntime gates inference: downloads work, inference is marked unavailable until
llama.cpp is linked. LlamaEngine.swift remains the integration point.

Phase 3, screen fitter: only the setup screen was built adaptively. The other screens were not reviewed on
device, so their portrait, landscape and keyboard behaviour is unverified.

Phase 4, AI Booster: AIBooster measures each reply in the generation loop (streamed pieces per second, first
piece latency, timing excluding model load). Modes change the context budget (0.5x, 1x, 1.5x) and unload after
reply (Memory Saver). Automatic mode uses thermal state. The dashboard shows measured values and system facts.
The app does not claim GPU acceleration, because it does not measure it.

Phase 5, llama.cpp: blocked, see the previous report. The framework is not linked, so no GGUF model runs.

## Requirements pass: token measurement, memory-safe modes, screen review, linking plan

1. Token measurement (done in code, not compiled): the generation loop now uses ChatSession.streamDetails and
   takes generationTokenCount and generateTime from MLX's completion report (Evaluate.swift:2534-2590 at the
   pinned mlx-swift-lm 3.32.3). Interrupted replies are not measured. Chunk-based rates were removed.
2. Memory-aware modes (done in code, pure rules, tested by AIBoosterTests): Performance needs 8 GB or more,
   a model estimate under 70% of physical memory, and a non-warm device, otherwise it falls back to Balanced.
   If MLX's measured active memory exceeds 70% of physical memory, Memory Saver is applied. Each mode sets the
   MLX cache limit (64 / 256 / 512 MB, via Memory.cacheLimit). Memory Saver unloads after each reply.
   Not used: os_proc_available_memory, because its Swift availability is not verified here.
3. Screen review: every fixed frame in Features was listed (30). Most are icon or dot sizes and were left
   alone. The Home screen's fixed 330 pt column was changed to a ViewThatFits split, side by side when it fits
   and stacked otherwise. The Models recommendation label is now flexible. Visual checks on device are still
   needed for every screen.
4. Onboarding and the attached reference screenshot: the setup screenshot was not in the uploads. Only the app
   icon and screen recordings were. The current setup screen follows the written spec. It must be checked
   against the actual screenshot once it is supplied.
5. GGUF downloads, cancellation and resumption: the code is implemented (GGUFDownloader, ModelManager
   downloadGGUF / runGGUFDownload, resume.data, GGUF magic check). It is NOT verified. No tests have been run,
   and huggingface.co is not reachable from this environment, so the downloads have never executed.
   Required verification on a Mac: unit tests against a local HTTP server that supports Range requests,
   covering full download, cancel-then-resume, and a non-GGUF response.
6. llama.cpp linking plan (verified facts plus steps):
   - The upstream build script produces build-apple/llama.xcframework with a static framework named llama
     (BUILD_SHARED_LIBS=OFF). Its module map is `framework module llama` with an umbrella Headers directory
     (build-xcframework.sh:181-183). `import llama` therefore resolves once the framework is linked, which is
     what LlamaEngine.swift's `#if canImport(llama)` expects.
   - The headers copied into the framework include tools/mtmd/mtmd.h and mtmd-helper.h (lines 169-170), so the
     multimodal API is in the same module. The vision path needs no second framework.
   - Metal shaders are embedded (GGML_METAL_EMBED_LIBRARY defaults to ON), so no .metallib resource needs copying.
   - The build links Foundation, Metal and Accelerate (build-xcframework.sh:377). The app target must link
     Metal.framework and Accelerate.framework, and the C++ standard library.
   Steps:
   a. Run the llama-xcframework workflow on GitHub and confirm it passes. Fix the script if it fails on the runner.
   b. Download the artifact and check the module map and headers. The zip is large, so do not commit it to git.
      Keep it in a GitHub release or fetch it in CI.
   c. Add the framework to project.yml as a target dependency (XcodeGen `framework:` entry, embed: false), and
      add Metal and Accelerate as sdk dependencies.
   d. Build. Then confirm GGUFRuntime.isInferenceAvailable is true and that `import llama` compiles in LlamaEngine.swift.
   e. Only after a successful build: load a small GGUF model, check a reply, and test a vision projector.
   Not verified: none of steps a to e has run.

## Release review fixes (this pass)

Verified from the source:
- project.yml had TARGETED_DEVICE_FAMILY "2" (iPad only). It is now "1,2" (iPhone and iPad).
- Info.plist had orientations only for iPad (UISupportedInterfaceOrientations~ipad). An iPhone key is now
  added with portrait and both landscape orientations.
- The old AutoScreenFitter scaled the whole app to a 760-820 pt iPad design. On a 390 pt iPhone that clamped to
  0.5 and made everything tiny. Scaling is removed. AutoScreenFitter now only gives each screen the full window.
  Screen layouts respond to their own space.

Changed in code (not compiled):
- GGUFDownloader: continuation and task are guarded by a lock. Cancelling before the task starts resumes the
  continuation with CancellationError, so it cannot hang. The file is staged beside its destination and installed
  with replaceItemAt or moveItem. Resume data is removed only after a successful install.
- ModelManager: a GGUF is installed only if the header is "GGUF" and the size matches the file list. Mismatches
  are deleted and reported as incomplete. Partial files are never listed as installed.
- Concurrent downloads of the same file are blocked by the per-model download task guard.
- AIBoosterView: uses the selected model's file size and MLX's measured active memory (published by
  GenerationService after each reply). Measured and estimated values are labelled.

Not verified:
- No Xcode, iOS SDK, or device in this environment. Nothing has been compiled or run.
- Downloader cancellation and resume: needs a local HTTP test with Range support on a Mac.
- iPhone and iPad layouts: not seen on a device. The Home screen split is verified only as code.
- MLX vision inference: the existing MLXVLM path is unchanged. It has not been run.
- GGUF runtime and GGUF vision: blocked until llama.cpp is linked (see the linking plan).
- Other screens: fixed-width containers were reviewed by listing; visual review is still needed for Chat,
  Models detail, Library, Agent, Voice, and Settings.

## Agent Chat: setup completion, dynamic sidebar, real orchestration (not compiled)

Implemented in code:
- Core/Agent/AgentTeam.swift: AgentTeamValidator. Pure rules: exactly one Leader, at least one Builder,
  at least three installed models, every assigned model installed and runnable, no removed models.
  chatAvailable(enabled:status:) decides whether the sidebar entry exists.
- Core/Agent/AgentSettings.swift: the single source of truth for the saved team (roles) and the enabled flag,
  both in UserDefaults. reset() clears the team and turns Agent Chat off. Conversations are kept.
- Features/Agent/AgentView.swift: "Complete setup" validates before switching Agent Chat on. Success and failure
  alerts. Problems are listed. The team editor saves each change.
- Sidebar: "Agent Chat" appears in an AGENT TEAM section only while the saved team is valid, with an animated
  entrance. If the team becomes invalid while Agent Chat is open, the user is returned to Agent Mode.
- Core/Agent/AgentChatStore.swift: separate agent conversations in AppPaths.support/AgentChats.json.
  Create, rename, delete (only that conversation), persistence, and per-conversation activity.
- Core/Agent/AgentOrchestrator.swift: a real turn. The Leader gets a JSON-structured plan request. Builders run
  one at a time, each on its own model, via engine.load and streamDetails. The Leader reviews results, and at most
  two revision rounds run. Unparseable replies fall back to plain text. Each step is recorded as an activity
  entry with its real duration. Stop cancels the current step.
- InferenceLease: regular chat and Agent Chat cannot run at the same time, because they share one engine.
- Features/Agent/AgentChatView.swift: the workspace, empty state with example prompts, team panel, activity log,
  stop button, and an unavailable state with a route back to Agent Mode.
- Tests: BLMTests/AgentTeamTests.swift covers validator rules, the plan parser, and the conversation store.

Limits and honest notes:
- Builders run sequentially. One MLX model is loaded at a time, so parallel Builders are not used.
- Model reloads happen when the next role uses a different model. Memory Saver unloads after each call.
- Leader and Builder roles are decided by structured replies from the models. Small models may not follow the
  JSON format reliably. In that case the Leader's text is shown as a direct answer, and the activity log says so.
- Agent Chat is text only. Attachments are not sent through the orchestrator yet.
- Not compiled, not run, and not tested on a device.

## Agent Chat refinements (not compiled)

1. Minimum team: two installed models (AgentTeamValidator.minimumInstalledModels = 2). Exactly one Leader and at least one Builder.
2. Additional Builders: allowed without more models. Covered by testAdditionalBuildersDoNotNeedMoreModels.
3. Entrance animation: SidebarView keeps .animation(spring, value: agentChatAvailable) on the Agent Chat row.
4. Immediate sidebar update: AgentSettings.isEnabled is @Published. Complete setup sets it, and SidebarView observes it.
5. Persistence: conversations are saved to AgentChats.json after each change. The selected chat is saved in UserDefaults.
   Team changes do not touch the conversation store.
6. Recovery: an unreadable AgentChats.json is moved aside as AgentChats.unreadable-<time>.json, never overwritten.
   Save failures are shown in Agent Chat. Invalid teams show the problems and a route to Agent Mode.
7. Sequential execution: AgentOrchestrator.maxParallelModels = 1. There is no task group. The engine loads one model at a time.
8. Stop: cancels the active step. MLX's stream cancels its generation task (checked in pinned mlx-swift-lm source,
   ChatSession.swift ~1403-1490 and Evaluate.swift ~2484). The generation checks cancellation per token.
   Steps still running are closed as stopped. The model is unloaded at the end of every turn, including after Stop.
9. Activity timeline: every entry comes from an orchestrator step (start and finish calls), not from generated text.

Remaining limitations:
- Not compiled. No Xcode build has been run.
- Not tested on a device. Real memory use with two or more MLX models has not been measured.
- Model switching reloads the model. Each Leader-to-Builder switch costs load time.
- The Leader's JSON plan depends on the model following instructions. Small models may fail, and the text fallback is used.
- Stopping during model loading may not interrupt the load itself.
- Agent Chat is text only.

## Voice orb and automatic silence pause

Implemented:
- Replaced the procedural `LiquidBubble` shown in Voice with `VoiceBubbleOrb`.
- Extracted the central glass sphere from the supplied BLM app mark into a transparent `VoiceBubble.imageset`; the original app icon artwork remains unchanged.
- Voice orb has a slow rotating sphere, two perspective orbital tracks, a moving glass satellite, a soft breathing glow, and microphone-level scaling. It uses the system Reduce Motion preference.
- Added automatic listening completion after 1.8 seconds of quiet, but only after microphone activity first crosses the speech threshold. New speech cancels and resets the silence countdown.
- Added a persisted Voice setting to enable/disable auto-pause; it defaults to enabled.

Not verified:
- Xcode compilation and AVAudioEngine/Speech behaviour on a physical iPad. Microphone thresholds can vary by device and environment; tune `speechActivityThreshold` if quiet speech is not detected or room noise keeps the listener active.

## Motion polish pass (December 6, 2026)

Implemented:
- Added reusable `BLMTransitions.screen` and `BLMTransitions.glass` transitions.
- Added `softAppear(delay:distance:scale:)` with a gentle opacity, blur, scale and offset entrance.
- Refined staggered reveals for setup and sidebar rows.
- Applied short staggered entrances to Home, Models, AI Tools, Agent and Voice content groups.
- Applied fade-through transitions to navigation, Voice transcript/reply cards, onboarding selection highlights and Library states.
- Added soft depth/blur to the sidebar drawer and an opacity content transition to the top-bar title.
- Motion modifiers honour the system Reduce Motion preference; root navigation respects the app's Reduce Animations preference.
- Added `DESIGN-ANIMATIONS.md` and a rendered Voice Orb motion reference under `Design-Previews/`.

Verification:
- All 61 Swift source files were parsed with Swift 6.2.1's frontend parser: no syntax diagnostics.
- `project.yml` is parseable YAML.
- ZIP integrity is checked after packaging.
- Not verified: Xcode compilation, SwiftUI type checking against the iOS SDK, device rendering, actual animation frame rate or battery use. Those checks require Xcode and an iPad.


## Native Apple Liquid Glass correction

The previous custom surface was a visual imitation built from `.ultraThinMaterial`, gradients, and strokes. It was replaced in the current source with Apple's public SwiftUI Liquid Glass APIs for iOS 26 and later:

- `glassEffect(_:in:)` for shape-based control surfaces and interactive text/composer surfaces.
- `GlassEffectContainer` and `glassEffectID(_:in:)` / `glassEffectTransition(_:)` for grouped and morphing controls.
- `.buttonStyle(.glass)` and `.buttonStyle(.glassProminent)` for native system button treatments.
- Standard information cards remain quiet content surfaces; the glass treatment is reserved for navigation, composer, popover, and other control-layer UI.
- Sheets no longer force `.ultraThinMaterial`, leaving the presentation appearance to the OS.
- All new APIs are guarded with `#available(iOS 26.0, *)`; the app's iOS 17 deployment fallback remains in place.

Verification for this pass: Swift syntax parser reports zero errors across all app and test Swift files. The Apple SDK is not installed in this environment, so API type-checking, Xcode compilation, screenshots, and physical-device appearance remain unverified.

## Native Apple Liquid Glass correction (iOS 26+)

This replaces the earlier custom-blur imitation for interactive controls. The prior `liquidGlass`
helper was primarily `.ultraThinMaterial` plus a hand-authored gradient and border; that is **not**
Apple's native Liquid Glass implementation.

Implemented in this correction:
- On iOS/iPadOS 26 and later, the shared control-surface helper uses SwiftUI `glassEffect`,
  with `.interactive()` for controls intended to respond to touch.
- Related controls are grouped in `GlassEffectContainer`; the selected sidebar item uses
  `glassEffectID` and `glassEffectTransition(.matchedGeometry)` for native glass morphing.
- Buttons on the sidebar, setup flow, chat, Agent screens, model screens and AI tools use the
  system `.glass` or `.glassProminent` button styles where appropriate.
- Search fields, chat composers, floating menus, the sidebar surface and selection indicator
  use the native glass material. File/activity/information cards remain subdued content surfaces
  rather than being blurred as decoration; their actual action buttons use native glass styles.
- Forced `.presentationBackground(.ultraThinMaterial)` overrides have been removed so sheets
  can use the system presentation treatment.
- iOS 17–25 retain a restrained custom material fallback. The iOS 26+ native API calls are
  guarded with `#available(iOS 26.0, *)`.

Verification:
- Parsed all 61 app and test Swift source files with Swift 6.2.1's `swiftc -frontend -parse`.
- Parsed `project.yml` and all asset-catalog JSON files.
- Confirmed the only remaining `.ultraThinMaterial` usage is in the pre-iOS-26 fallback.
- Confirmed no `.presentationBackground(.ultraThinMaterial)` overrides remain.
- **Not verified:** SwiftUI type-checking, Xcode build, simulator output, or visual rendering on an
  iPad. This environment has no Xcode or Apple SDK, so those checks must still be run on macOS.
