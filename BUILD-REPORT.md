# BLM — build and verification report

## Environment used for this work

Linux container. **No Xcode, no Swift toolchain, no iOS SDK, no iPad, and no access to huggingface.co.** Nothing here has been compiled or run on a device.

## What was verified

| Check | Result |
|---|---|
| Swift syntax, all 27 `.swift` files (tree-sitter Swift grammar) | Pass: 0 parse errors |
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
