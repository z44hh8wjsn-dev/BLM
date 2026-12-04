# BLM

**A private, on-device AI assistant for iPad.**

BLM runs language and vision-language models locally on your iPad using Apple's MLX ecosystem. Download or import a compatible model, chat with it, ask questions about images, and work with documents — without sending your conversations to a third-party AI API.

> **Project status:** Active development. The source has not yet been compiled or tested on a physical iPad. See [BUILD-REPORT.md](BUILD-REPORT.md) for the exact verification status and known limitations.

## What BLM can do

- **On-device AI chat** — stream responses from a locally installed MLX model.
- **Image understanding** — attach images and use supported vision-language models.
- **Model library** — browse built-in models, search Hugging Face for MLX and GGUF repositories, and filter by estimated device fit.
- **Model management** — download, import, validate, select, cancel, retry, and delete model files.
- **Device-aware recommendations** — estimate memory and storage fit before downloading. These are estimates, not guarantees.
- **Document understanding** — extract and ask questions about supported documents and files.
- **Conversation library** — save, search, rename, and delete conversations.
- **Voice interface** — speech input and spoken responses, with a custom animated LiquidBubble visualizer.
- **Export** — save supported outputs as PDF, TXT, Markdown, CSV, or JSON.
- **Privacy controls** — Local-only mode disables Hugging Face search and downloads.

## Screens and experience

BLM is built as a native SwiftUI iPad app with a restrained monochrome visual system, translucent glass surfaces, subtle motion, and a custom voice visualizer. Layouts are designed to adapt to iPad portrait and landscape.

The app respects Reduce Motion in the animation paths documented in the build report. Final visual polish and interaction behaviour still need to be checked on a real device.

## Models and compatibility

BLM uses the MLX Swift language-model and vision-language runtimes.

| Model family / format | Current status |
|---|---|
| Compatible MLX language models | Supported, subject to architecture and memory checks |
| Compatible MLX vision-language models | Supported when model configuration includes vision components |
| GGUF search results | Discoverable, but not runnable in this build |
| Unsupported architectures | Rejected with an explanation |

The built-in catalogue includes compact text models and vision models such as Qwen2-VL 2B and SmolVLM. Model sizes and memory-fit labels are estimates. Always check the model card and available storage before downloading.

Only one model is kept resident at a time. BLM unloads the previous model when switching models, and includes memory-warning handling.

## Device target

- **Platform:** iPadOS
- **Deployment target:** iPadOS 17.0
- **Bundle identifier:** `com.BLM.app`
- **App display name:** BLM
- **Design baseline:** iPad A16 with 6 GB RAM

The device baseline is a development target, not a promise that every model will fit or run smoothly. Larger models may be slow, exceed available memory, or be unsuitable for a 6 GB device.

## Build requirements

- macOS 15 or later
- Xcode 26 or later
- XcodeGen
- An iPad for real-device testing
- An Apple Developer account or suitable signing setup for installing on a physical device

The pinned `mlx-swift-lm` dependency uses Swift tools 6.2, which requires a compatible Xcode toolchain.

Install XcodeGen:

```bash
brew install xcodegen
```

## Build and run

Clone the repository:

```bash
git clone https://github.com/z44hh8wjsn-dev/BLM.git
cd BLM
```

Generate and open the Xcode project:

```bash
xcodegen generate
open BLM.xcodeproj
```

Then:

1. Select the **BLM** app target.
2. Open **Signing & Capabilities** and select your development team.
3. Check the app's entitlements and signing configuration.
4. Select a physical iPad as the run destination.
5. Let Xcode resolve the Swift package dependencies.
6. Build and run the app.

After launch, open **Models**, choose a compatible small model, download it, select **Use model**, and start a conversation.

## Project structure

```text
BLM/
├── App/                 App entry point and dependency wiring
├── Core/
│   ├── Engine/          MLX language and vision inference
│   ├── Generation/      Streaming, prompts, routing, and settings
│   ├── Models/          Catalogue, search, download, import, validation
│   ├── Device/          Hardware profile and model-fit estimates
│   ├── Storage/         Conversation persistence and app paths
│   ├── Documents/       File extraction, chunking, and export
│   └── Voice/           Speech recognition and spoken responses
├── Components/          Glass surfaces, animation, controls, and shared UI
├── Features/            Home, Chat, Models, Library, AI Tools, Voice, Settings
├── Resources/           App assets and visual resources
└── BLMTests/            Unit tests
```

## Privacy

- Model inference and conversation processing are designed to run on the device.
- Model discovery and downloads use Hugging Face when online search is enabled.
- Local-only mode disables those Hugging Face network requests.
- Speech recognition uses Apple's Speech framework; availability and processing behaviour can depend on the language and system configuration.
- BLM does not require a third-party AI API key or a BLM account.

Review iPadOS permissions and system speech settings before using voice features.

## Known limitations and verification

This repository is still under development. The current source has not been fully compiled or exercised on an iPad in the environment used for the latest source pass.

Examples of work that still needs real-device verification:

- Xcode compilation, package resolution, and unit-test results.
- Model downloads, loading, image prompts, and long conversations.
- Actual memory use and performance on the target iPad.
- Voice capture and playback across supported languages.
- Document extraction, OCR accuracy, and export formatting.
- Portrait and landscape layout, sidebar interactions, animation smoothness, and battery use.

Additional known limitations:

- GGUF models can be searched for, but a GGUF inference backend is not bundled.
- Spreadsheet and presentation formats such as XLSX and PPTX are not supported by the current document pipeline.
- Scanned-document OCR and some speech features depend on Apple's on-device frameworks and language support.
- Device-fit and model-size figures are estimates and may differ from real runtime use.

For the detailed implementation notes, compile risks, and verification checklist, read [BUILD-REPORT.md](BUILD-REPORT.md).

## Contributors

- Claude
- ChatGPT
- Gemini

These AI assistants are credited for contributing to the development of BLM.

## Contributing

Bug reports, reproducible test cases, and focused pull requests are welcome. Please include:

- iPad model and iPadOS version
- The model being used, if relevant
- Steps to reproduce
- The exact error message or relevant log

Please distinguish verified behaviour from assumptions, especially for model compatibility and memory estimates.

---

**BLM** — local intelligence, on your iPad.


## Early preview and bug reports

BLM is an early preview. Bugs, crashes, missing features, and unexpected results are possible. Keep backups of important work while testing, and report problems as soon as they occur using the in-app **Report a bug** link or the [GitHub bug report form](https://github.com/z44hh8wjsn-dev/BLM/issues/new?template=bug_report.md).

## Publishing an IPA

Push a version tag such as `v1.0.1` to run the iOS build, simulator tests, and unsigned IPA packaging workflow. If the build and test jobs pass, GitHub Actions publishes the IPA as a prerelease asset. The published IPA is unsigned and must be signed before installation.
