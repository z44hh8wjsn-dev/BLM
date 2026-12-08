# BLM update — implementation status

## Included in the current main branch

- **Auto Aim (always on):** the shared pressable and native Liquid Glass button styles have invisible 56 pt minimum hit areas. The chat attachment (+) button has a 64 pt target. There is no Auto Aim setting or off switch. This catches near-misses within those targets; iPadOS does not let an app move arbitrary system-wide touches to controls outside BLM.
- **Automatic screen audit (always on):** after navigation and app resume, and every 12 seconds while BLM is foregrounded, the app captures its own window at reduced resolution and runs Apple's on-device Vision OCR and image classification. It also checks for a repeated, flat outer-edge strip that sharply differs from the nearby background.
- **Automatic bug report drafting:** clear visible loading, connection, and permission failure text—or a strong background-edge mismatch—opens Report Bugs and pre-fills the screen name, timestamp, recognized evidence, and visual observations. The report remains editable; no screenshot is saved or uploaded, and no report is submitted automatically.
- **Background fit:** the root no longer clips the ambient background after it extends into the safe areas. The window has a full-bleed dark base while foreground controls retain normal safe-area and keyboard behavior.
- **Apple Shortcuts:** Ask BLM is exposed as an App Intent with a free-text Message parameter. The Siri phrases are fixed app-name phrases; the message is entered in the Shortcuts action editor and is handed to BLM's chat composer.
- **Web search:** use the chat + menu → Web search, or type `/web your search`. BLM retrieves DuckDuckGo result titles, links, and excerpts, then passes the excerpts to the selected on-device model. Search is blocked while Local-only mode is enabled; the search phrase is sent to DuckDuckGo.
- Existing AI Booster memory/thermal controls, local document extraction for supported formats, MLX/GGUF inference paths, and native Liquid Glass UI remain in place.

## Vision model packaging boundary

The automatic screen audit uses the iPadOS Vision framework for OCR and image classification, plus a local pixel-based background-edge heuristic. The underlying Apple Vision models are supplied by iPadOS and are **not generative VLM weights embedded in the BLM IPA**. The current audit does not perform open-ended visual reasoning and cannot reliably diagnose every layout defect. The repository's MLX/llama.cpp vision-language model runtimes are available for supported models, but those model weights are downloaded separately rather than bundled in the IPA.

## Still not included from the earlier feature request

- Local diffusion image generation inside ordinary chat. There is no validated on-device diffusion runtime and packaged model in this project.
- Downloadable Hugging Face neural TTS voice models. Voice currently uses Apple's Speech recognition and AVSpeechSynthesizer.
- Universal extraction for every file type. The existing extractor handles supported PDF, text/code, CSV, HTML/RTF, image, and audio formats; Excel and PowerPoint files still return an explicit unsupported-format message.

## Validation

- The iOS build and XCTest status must be read from the GitHub Actions run for the latest `main` commit.
- A successful simulator/build pipeline does not replace interaction testing on the target iPad.


## BLM 2.0.0 preview update

- MetricKit crash diagnostics are collected when iPadOS delivers them; BLM also flags an unclean previous app session. Force-quits and memory-pressure termination may not be distinguishable from an app crash.
- The Report Bugs screen now uses a responsive, edge-to-edge diagnostics workspace designed for iPad landscape and compact windows.
- AI app control is restricted to BLM navigation, installed-model selection, and selected non-destructive settings.
- The app can keep the display awake during AI tasks and automatically unload models after each reply. The selected model is loaded again on the next request.
- Compatible vision models receive the actual attached image. Updated visual instructions ask for scene-level and interface-level analysis rather than relying on OCR or object labels alone.
- DOCX, XLSX and PPTX text can be extracted locally. Legacy Office formats, some embedded media, complex formatting and arbitrary binary formats remain unsupported.
- The guided walkthrough uses staggered entrances, a moving glass highlight and slow ambient lighting, while respecting Reduce Motion.
