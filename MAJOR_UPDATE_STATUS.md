# BLM update — implementation status

## Included in this source update

- **Auto Aim (always on):** the shared pressable button style now has an invisible minimum 48 pt hit target. A small touch miss around compact buttons such as the chat composer plus button can still activate the control. There is no disable switch. This corrects near-misses inside BLM; it does not inject taps outside the app.
- **Automatic screen error reporting:** after navigation or app resume, and every 12 seconds while the app is foregrounded, BLM captures its own visible window at reduced resolution and runs Apple Vision's on-device OCR and image classification. Clear on-screen loading, connection, or permission error phrases open the in-app Report Bugs section with the screen name and recognized evidence prefilled. The screenshot is not saved or uploaded; the report is editable and is never submitted automatically.
- **Background fit:** the root no longer clips the ambient background after it ignores the safe areas. The black window canvas remains full bleed while foreground controls retain normal safe-area and keyboard behavior.
- **Apple Shortcuts:** the Ask BLM App Intent accepts a message, opens BLM, and places it in a new chat composer for the selected local model.
- **Web search:** use the chat + menu → Web search, or type `/web your search`. BLM retrieves DuckDuckGo result titles, links, and excerpts, then passes the excerpts to the selected on-device model for summarization. Search is blocked while Local-only mode is enabled. The search phrase is sent to DuckDuckGo.
- Existing local document extraction, AI Booster memory/thermal controls, GGUF/MLX vision paths, and native Liquid Glass UI remain in place.

## Important vision-model packaging boundary

The repository includes Vision-capable MLX/llama.cpp runtimes and Hugging Face catalogue entries, but **the actual vision-language model weight files are not embedded in the IPA**; those model weights are downloaded separately. This update's automatic screen monitor uses Apple's on-device Vision framework for OCR and image classification. The framework is supplied by iPadOS; it is not a generative VLM model bundled inside the IPA, and it does not perform open-ended visual reasoning. The screen monitor therefore detects clear visible error messages, not every possible visual/layout defect.

## Still not included

- Local diffusion image generation inside ordinary chat. The repository has no compatible on-device diffusion runtime or packaged diffusion weights. A genuine implementation needs a validated runtime/model pair, not a placeholder.
- Downloadable Hugging Face neural TTS voice models. The current app uses Apple's Speech and AVSpeechSynthesizer path but has no neural TTS inference runtime.
- Universal extraction for every file format. Existing formats are extracted locally; Excel and PowerPoint still return an explicit unsupported-format message.

## Validation

- Changes are committed on a feature branch for CI review.
- Swift syntax, a full Xcode build, simulator tests, and physical iPad interaction still need to be checked before calling this production-ready.
- The existing CI workflow file is unchanged.
