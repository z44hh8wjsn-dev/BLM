# BLM 2.0.0 — implementation status

## Existing BLM features retained

- Auto Aim provides larger tap targets for app controls.
- The local screen auditor uses on-device Vision OCR/classification and a conservative pixel-edge heuristic; screen captures remain in memory.
- Apple Shortcuts can send a text prompt into BLM chat.
- Web Search retrieves DuckDuckGo result titles, links and excerpts for the selected on-device model.
- AI Booster, local MLX/GGUF inference, supported local document extraction, and native Liquid Glass components remain available.

## Added in the 2.0 preview branch

- **iPad layout:** Report Bugs is now a full-canvas responsive diagnostics workspace, with a two-column landscape layout and a stacked compact layout. The page no longer relies on a small inset Form with a large unused black area.
- **Crash diagnostics:** BLM records unclean sessions and subscribes to MetricKit. When iPadOS delivers a crash payload, the report includes the system-provided termination reason, exception details, and call stack. MetricKit reports may arrive later; an unclean session alone cannot distinguish a crash from force-quit or operating-system termination.
- **Walkthrough motion:** page content enters with staggered animation, a moving Liquid Glass edge highlight, animated progress indicator, and slow ambient lighting. Reduce Motion is respected.
- **Photo analysis:** compatible MLX VLM or GGUF models with a matching multimodal projector receive the actual attached image. Their prompt now asks for scene-level detail, spatial relationships, screenshot layout inspection, and explicit uncertainty. OCR and object labels remain supporting clues, not a substitute for the image.
- **File extraction:** existing PDF, text/code, CSV, RTF/HTML, image, and supported audio extraction remains. Added local DOCX, XLSX and PPTX text extraction. Unknown extensions are offered by Files and accepted only when their contents can be decoded as ordinary text. Unsupported binary/proprietary formats still require conversion; no claim is made that every possible file can be decoded.
- **AI control:** the model can request validated BLM navigation, new conversations, installed-model selection, and selected non-destructive preferences. It cannot control other apps or perform destructive actions, sharing, purchases, signing, or report submission.
- **Keep awake:** the app can prevent auto-lock while chat or Agent Mode is actively working, controlled by a setting.
- **Automatic model offload:** when enabled, model weights are unloaded after replies/Agent tasks and loaded again on the next request. The user can disable this behavior.
- **Build metadata:** project version is 2.0.0, build 2. ZIPFoundation 0.9.21 is used for bounded, in-memory Office archive extraction.

## Validation

GitHub Actions must complete the iOS build and iPad simulator tests for the PR head before the update is considered build-verified. A simulator run does not replace testing on the physical iPad.
