# BLM major update — implementation status

This update adds a first version of automatic runtime-error diagnosis. When local inference fails, BLM now classifies common memory, network, model-compatibility, vision-projector, and permission errors and shows practical recovery steps in the failed assistant message. Unknown errors retain their original diagnostic text. The detector is dependency-free and covered by unit tests.

## Existing capabilities retained

- MLX text/vision and the existing GGUF runtime integration remain in place.
- Existing local attachment extraction remains in place for the formats implemented by `DocumentExtractor` (PDF, text/code, CSV, HTML/RTF, supported images, and audio transcription).
- Existing Voice mode continues to use Apple's speech recognition and AVSpeechSynthesizer, including its silence auto-pause setting.
- Existing adaptive layout, onboarding, and native Liquid Glass code are retained.

## Not included / not claimed in this build

- On-device diffusion image generation is not integrated. A compatible diffusion runtime and model packaging path must be selected and validated for the target iPad before BLM can claim local image generation.
- Apple Shortcuts/App Intents integration is not included in this build.
- General-purpose web search is not integrated in this build.
- Downloadable Hugging Face neural voice models are not integrated; Voice remains on Apple's speech services.
- The document reader does not extract every possible file format. Unsupported formats return a clear error instead of being silently treated as readable.

These items are deliberately not represented by placeholder controls or fake success states.

## Validation performed

- Swift parser check for the changed Swift sources and tests.
- YAML parse check for `project.yml`.
- Architecture scan: MLX imports remain restricted to the inference boundary files.
- CI workflow file is unchanged.

A full Xcode build and XCTest run still require Xcode on macOS and an iOS device/simulator environment.
