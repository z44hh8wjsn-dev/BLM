# BLM — Getting Started

This guide matches the current source tree and the app's first-run walkthrough.

## 1. Finish device setup

Choose the device family shown by the setup screen. The guided walkthrough appears next. You can skip it and reopen it later from **Settings → Getting started → Replay guided walkthrough**.

## 2. Install a model

1. Open **Models** from the sidebar.
2. Review the model's download size, estimated memory fit, and free-storage warning.
3. Choose a model that is marked runnable in this build, download it, and select it as the active model.
4. Return to **AI Chat** and start a conversation.

The memory and storage numbers are conservative estimates, not guarantees. Keep free space available for both the downloaded files and unpacking. Large models can still be closed by iPadOS under memory pressure.

### GGUF models and image input

This build includes the `LlamaSwift` llama.cpp runtime for on-device GGUF text generation. To use one:

1. Open **Models → Hugging Face → GGUF** and search for a GGUF repository.
2. Open its variants and choose a quantization that fits the iPad's memory estimate. On a 6 GB iPad, begin with a smaller quantization and keep the context conservative.
3. Download the language-model `.gguf` file, then open its model detail and choose **Use model**.
4. Return to Chat and send a normal text prompt. GGUF generation streams through the same conversation UI as MLX.

For image understanding, the language model must support vision and use its matching `mmproj` projector:

1. Open the same repository's GGUF variants for the installed language model.
2. Under **GGUF vision input**, choose the projector that belongs to that model and install it.
3. Attach an image to a new Chat message. BLM passes the image file and prompt to llama.cpp's multimodal `libmtmd` path.

A projector is a separate file and can be large. A projector from a different architecture or model family may fail to load; BLM reports that error rather than silently treating text-only GGUF as vision-capable. The `libmtmd` interface is described upstream as experimental, so model support varies. GGUF files remain local after installation; Hugging Face is contacted for discovery and download only.

The bundled `llama.swift` XCFramework supports iOS devices but does not include an iOS Simulator slice. The app CI device build uses the generic iOS destination; the logic-test bundle does not link the app runtime package.

## 3. Chat, documents, and images

- Chat requires an installed model supported by the current runtime.
- The Library and attachment pipeline can extract text from supported document formats on-device.
- Large documents may be shortened to fit the model's context budget.
- Image understanding requires a model with vision support. A text-only model cannot inspect the image itself.

## 4. Voice

Open **Voice** and start listening when ready. iPadOS asks for microphone and speech-recognition permission when the feature first needs access. The silence auto-pause setting ends listening after the configured quiet interval. Apple on-device speech recognition is used when available; otherwise Apple's speech service may process the audio.

## 5. Agent Mode

Agent Mode needs at least two installed models in this build: one assigned as **Leader** and at least one assigned as **Builder**. Configure roles in **Agent**, validate the team, and enable it. **Agent Chat** appears only while the saved team is valid. Builders run one after another to avoid loading several models at once.

## 6. Privacy and network use

Chat generation and conversation history are kept in the app's private storage on this iPad. Model downloads contact Hugging Face. **Local-only mode** blocks new model downloads; it does not disable local inference for models already installed. Voice recognition can use Apple's speech service when on-device recognition is unavailable for the selected language.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Chat says no model is selected | Install a runnable model and choose it as the active model in Models. |
| A model fails while loading | Check the memory-fit estimate, close other demanding apps, and try a smaller model. |
| Download cannot start | Check internet access, Local-only mode, and available storage. |
| Image questions do not work | Check that the installed model supports vision, its matching `mmproj` projector is installed, and the selected model is the GGUF entry you configured. |
| Agent Chat is missing | Open Agent and fix the Leader/Builder assignments and installed model requirements. |
| Voice input does not start | Check microphone and speech-recognition permissions in iPad Settings. |

BLM is an early preview. Keep backups of important work and report bugs with the device model, iPadOS version, model name, and a description of what happened. Do not include private conversations, tokens, or personal files in a bug report.
