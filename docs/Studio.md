# FlowVoice Studio · 3.3 on Mac

Studio provides optional text tools. Local dictation works without an account or API key.

## Dictation and History

FlowVoice 3.3 uses built-in Fluid Speech Mini for English input. Earlier bilingual History entries remain readable. Check names, amounts and dates in saved transcripts. For other dictation languages or macOS 14, use the [3.1 download](https://github.com/nocodeafrica/whisper/releases/download/v3.1.0/FlowVoice-3.1.0-arm64.dmg).

## What to try

Open **Studio** with **⌘4**. Choose a mode on Home or start directly from Studio.

- **Builder** turns a spoken product idea into a brief with requirements, constraints, questions and acceptance checks. Open **Verify** to check the results yourself. It does not run tests on the target app.
- **Speak & point** lets you explain a change while looking at another app. During a recording, hover over a control and press **⌘⇧P**. Each deliberate mark captures a crop around the cursor, a short trail and the time. Up to 12 marks are supported. macOS may request Screen Recording access. Open **Marks** to inspect every image and export a Markdown brief and numbered images into a new local folder. Review the crops for private information before sharing them.
- **Meeting** shows suggestions for decisions, commitments, open questions, additional work and possible changes to project agreements. Mark suggestions as resolved and optionally enter a topic to watch for. The assistant can label original excerpts and prepare a follow-up, actions and a proposal outline. Confirm the people, terms and dates yourself. Capture uses the selected microphone. It cannot hear remote participants through headphones. Get permission from participants first.
- **Workflows** offers bug reports, proposals, developer briefs, sales calls and ideas. Write your own instructions, or export and import a workflow as JSON. Review imported instructions before saving. To invoke one by voice, begin a short dictation in English with “Run workflow Bug report” and describe the issue. Open the saved entry to review the result. The app prepares drafts and never automatically sends email or writes to a CRM.
- **Memory** is opt-in. Create a project, save an approved topic and decision, then update the same topic to supersede it. You can inspect previous versions or forget a topic. Questions use the selected project’s approved notes and up to five related recordings made with memory on. Review the linked sources. A saved project note is an independent copy. Deleting a recording does not remove that note. Forget it in Memory.

## What runs locally

[Fluid Speech Mini by FluidVoice](https://huggingface.co/FluidVoice-Labs/fluid-speech-mini-coreml) is the sole dictation engine. It is built on NVIDIA Parakeet TDT 0.6B v3 and Moondream Parakeet Ultra. The optional [Qwen assistant](https://ollama.com/library/qwen3.5:4b) handles local text tasks. Optional Claude cleanup and selected-text edits send text to Anthropic when enabled with your API key.
