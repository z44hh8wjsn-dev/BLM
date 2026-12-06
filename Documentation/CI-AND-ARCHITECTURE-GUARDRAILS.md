# BLM — CI and Architecture Guardrails

These project rules are intended to keep the iOS CI build and simulator-safe logic tests stable.

## Source boundaries

- App code belongs under `BLM/`; the app target discovers it through the existing `- path: BLM` source entry.
- Pure logic belongs in `BLM/Core/` and should use Foundation only.
- SwiftUI screens belong in `BLM/Features/<Area>/`; reusable UI belongs in `BLM/Components/`.
- MLX imports and MLX message conversion belong only in `InferenceEngine.swift`, `GenerationService.swift`, and `LlamaEngine.swift`. Other files should exchange plain Swift data.
- A pure logic file used by tests must also be listed in the BLMTests `sources:` list in `project.yml`. Tests compile sources directly and must not import the app module with `@testable`.

## iOS and UI compatibility

- The deployment target is iOS 17.0. Do not introduce APIs newer than the deployment target without an availability check and a working fallback.
- Use the existing `Palette` and `.liquidGlass` extensions in `Theme.swift`; do not create a second theme.
- Do not use the newer SwiftUI Photos picker item APIs. Use `PhotoPickerSheet` backed by `PHPickerViewController`.
- Break complex SwiftUI expressions into named local values and small view properties to keep compiler type-checking tractable.
- Any newly added hardware access must have the matching one-line purpose in `Info.plist`.

## Models and Agent Mode

- Add new supported model types to `ModelDefinition.supportedModelTypes`; vision architectures also need the required vision configuration and registry entry.
- GGUF inference uses the `LlamaSwift` llama.cpp runtime through `LlamaEngine.swift`. Keep every llama.cpp / libmtmd import and C interop inside that boundary. `GGUFRuntime.isInferenceAvailable` must reflect whether the package is linked; image input additionally requires a verified matching `mmproj` file and a successful `mtmd_support_vision` check at model load.
- Keep Hugging Face calls on the pinned swift-huggingface 0.9.0 API already used by the project. Do not add dependencies without declaring their products in `project.yml`. The app target links `LlamaSwift`; the simulator-safe logic-test target intentionally does not.
- `LlamaSwift` currently ships an iOS-device XCFramework slice but no iOS Simulator slice. Keep the CI app build on `generic/platform=iOS`; do not link this product into the simulator logic-test target.
- Keep Agent parsing and prompt construction in dependency-free logic files. Keep orchestration separate from the MLX boundary.
- When adding enum cases, update every exhaustive switch.

## Build identifiers and workflow

- Preserve `PRODUCT_BUNDLE_IDENTIFIER = com.BLM.app` and `PRODUCT_NAME = BLM`.
- Do not modify `.github/workflows/ios-build.yml` unless the project owner explicitly requests a workflow change.
- Do not add secrets or tokens to source code. Store user-provided credentials through the app's secure settings path.

## Pre-zip checks

1. MLX imports appear only in the three approved boundary files.
2. No unsupported Photos picker item references or macOS-only Word reader API names remain.
3. Test files do not import the application module through a testable import.
4. Every view reading an environment object declares the corresponding `@EnvironmentObject`.
5. Any pure logic source imported by tests appears in `BLMTests` sources.
6. `project.yml`, app identifier, product name, and the protected CI workflow remain unchanged unless explicitly approved.
7. Validate asset JSON, Swift syntax, ZIP integrity, and run the available tests/build checks. Report unavailable Xcode compilation honestly.
