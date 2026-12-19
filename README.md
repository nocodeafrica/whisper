# FlowVoice for Mac

Dictate into a message, draft an email or follow a conversation as it turns into text. FlowVoice is a native Mac app that runs built-in Fluid Speech Mini on Apple silicon.

[**Explore FlowVoice**](https://flow.ainative.ventures/) · **[Download FlowVoice 3.3 for Mac](https://github.com/nocodeafrica/whisper/releases/download/v3.3.0/FlowVoice-3.3.0-arm64.dmg)** · [Release notes and checksum](https://github.com/nocodeafrica/whisper/releases/tag/v3.3.0) · [Setup guide](SETUP.md)

macOS 15 or later · Apple silicon (M1 or newer) · Developer ID signed and notarized by Apple

![FlowVoice showing a live transcript with sample text and a timeline](site/assets/transcript.png)

Version 3.3 uses English dictation. Earlier bilingual History entries remain readable. For macOS 14 or other dictation languages, use the [3.1 download](https://github.com/nocodeafrica/whisper/releases/download/v3.1.0/FlowVoice-3.1.0-arm64.dmg). Updates are manual.

## Start talking

1. Open the disk image, drag **FlowVoice** into **Applications** and launch it there. Quit any previous copy first.
2. Allow **Microphone** for recording and **Accessibility** for global shortcuts and text insertion. If you used a development build, macOS may ask for these permissions again.
3. The speech model is built in. On first launch, give your Mac a moment to prepare it. Once **Ready to dictate** appears, hold **fn** in a text field, speak, then release to insert the result. You can change the keys in **Shortcuts**.
4. For a longer conversation, click **Start dictation** on Home. Watch the live transcript and choose **Finish** to save it to History. FlowVoice records your selected microphone, so it can hear only what that microphone picks up.

## Inside FlowVoice

- **Live transcription** processes speech in short sections while you talk. Click the floating waveform to follow along. Drag the waveform or timer to move the recorder.
- **Recovery** keeps unfinished work on this Mac. Choose **Finish** or **Retry** on Home, copy the words so far, or export the saved audio.
- **History and Dictionary** let you find, edit and pin transcripts and correct frequently misheard names.
- **Appearance** offers ten waveform styles and six colors.

## Privacy

Audio stays on your Mac. FlowVoice removes temporary recording files after saving the transcript or when you discard the recording. Saved text remains in local History until you delete it. Normal dictation needs no account or API key.

The optional local Qwen assistant helps with text tasks. Optional Claude text cleanup and voice edits send text to Anthropic if you supply an API key and use those features. Recordings of a minute or longer skip cleanup and spoken editing commands by default. See [setup and privacy details](SETUP.md).

## Development

Use Xcode and Python 3.9 or later. Run `python3 scripts/prepare-fluid.py` before Swift tests or opening the Xcode project. Run `swift test --scratch-path .build/fluid-swift -j 6` from this directory. See [local setup](SETUP.md) and [distribution](scripts/distribution/README.md).

The public site lives in `site/`. If you have multiple Cloudflare accounts, set `CLOUDFLARE_ACCOUNT_ID` to the account that owns `ainative.ventures`. From the repository root, run `wrangler deploy --dry-run` to check the configuration and `wrangler deploy` to publish to `flow.ainative.ventures`. The installer is hosted separately on GitHub Releases.

FlowVoice uses [Fluid Speech Mini by FluidVoice](https://huggingface.co/FluidVoice-Labs/fluid-speech-mini-coreml), built on NVIDIA Parakeet TDT 0.6B v3 and Moondream Parakeet Ultra, and [Geist](Sources/FlowVoice/Resources/Fonts/GEIST-OFL.txt). The download includes third-party notices.
