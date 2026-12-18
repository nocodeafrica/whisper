# FlowVoice Studio · 3.2 on Mac

This is a private evaluation build. The published 3.1 download has the previous interface and capabilities. Studio is free and has no sign-in or payment step.

## Speak in one language and write in English

1. Open **Settings → Languages** or use the globe on Home. Choose the language you expect to speak. An arrow beside it means the corresponding pack needs setup.
2. Turn on **English output** on Home. Start a recording. The original appears every few seconds. For longer recordings, English previews start after about twelve seconds when the assistant can keep up.
3. Finish. Open the entry in History and choose **English** to compare and copy both versions. **Original** is the speech model’s unedited hypothesis. **Text** is a separate editable copy. **Actions** can translate an older recording or retry a failed translation.
4. For short dictations into another app, the English version goes into the original field if it still has focus at translation time. Check names, amounts and dates. Chichewa and Chiyao open for review by default. This can be changed in Languages. Long translations finish in History.

The local assistant is required for automatic English output. English selected as the spoken language skips translation. Whichever language you choose, the original can contain recognition errors. A saved transcript remains available even when a model fails, the app closes mid-translation or the user deletes an exported file. An interrupted recording before the first successful save can be resumed from **Unfinished recordings**. The app deletes its temporary audio after saving the original. Keep an independent recording if you need to retain the sound.

## What to try

Open **Studio** with **⌘4**. Choose a mode on Home or start directly from Studio.

- **Builder** turns a spoken product idea into a brief with requirements, constraints, questions and acceptance checks. Open **Verify** to check the results yourself. It does not run tests on the target app.
- **Speak & point** lets you explain a change while looking at another app. During a recording, hover over a control and press **⌘⇧P**. Each deliberate mark captures a crop around the cursor, a short trail and the time. Up to 12 marks are supported. macOS may request Screen Recording access. Open **Marks** to inspect every image and export a Markdown brief and numbered images into a new local folder. Review the crops for private information before sharing them.
- **Meeting** shows suggestions for decisions, commitments, open questions, additional work and possible changes to project agreements. Mark suggestions as resolved and optionally enter a topic to watch for. The assistant can label original excerpts and prepare a follow-up, actions and a proposal outline. Confirm the people, terms and dates yourself. Capture uses the selected microphone. It cannot hear remote participants through headphones. Get permission from participants first.
- **Workflows** offers bug reports, proposals, developer briefs, sales calls and ideas. Write your own instructions, or export and import a workflow as JSON. Review imported instructions before saving. To invoke one by voice, begin a short dictation in English with “Run workflow Bug report” and describe the issue. Open the saved entry to review the result. The app prepares drafts and never automatically sends email or writes to a CRM.
- **Memory** is opt-in. Create a project, save an approved topic and decision, then update the same topic to supersede it. You can inspect previous versions or forget a topic. Questions use the selected project’s approved notes and up to five related recordings made with memory on. Review the linked sources. A saved project note is an independent copy. Deleting a recording does not remove that note. Forget it in Memory.

## What runs locally

English, existing Whisper languages and the alternate Afrikaans and Kiswahili choices use WhisperKit. New models download once. No credentials or hosted model account are needed. No models are embedded in the app.

| Pack | Languages in the main picker | Requirements |
| --- | --- | --- |
| [Ukuzola](https://huggingface.co/StargateAfrica/Ukuzola-0.24B) | isiZulu, isiXhosa, siSwati, isiNdebele | 488 MB, whisper.cpp |
| [Hleba](https://huggingface.co/StargateAfrica/Hleba-0.24B) | Sepedi, Sesotho, Setswana | 488 MB, whisper.cpp |
| [Hlevetela](https://huggingface.co/StargateAfrica/Hlevetela-0.24B) | Tshivenda, Xitsonga | 488 MB, whisper.cpp |
| [Omnilingual ASR](https://github.com/facebookresearch/omnilingual-asr) · [Core ML conversion](https://huggingface.co/aoiandroid/omni-asr-coreml-macos) | Afrikaans, Kiswahili, Chichewa, Chiyao | 327 MB, CPU |
| [Qwen 3.5 4B](https://ollama.com/library/qwen3.5:4b) | English output, writing, visual labels, project questions | About 3.3 GB, Ollama |

The speech packs recognize language groups. A language selection chooses the pack and the translation prompt. Omnilingual’s CTC decoder identifies speech automatically. It cannot be forced to use just one language. English and the other ten spoken official languages of South Africa are available for evaluation, along with the three additional languages. South African Sign Language requires a visual system and is outside this speech decoder’s scope.

On another Mac, install whisper.cpp with `brew install whisper-cpp` (tested on 1.9.2) and [Ollama](https://ollama.com/download/mac). Use **Settings → Languages** and **Settings → Assistant** to download models. FlowVoice verifies speech downloads against pinned SHA-256 hashes and starts a dedicated Ollama process on loopback with cloud features disabled. The speech packs live in `~/Library/Application Support/FlowVoice/Speech`. The assistant uses the adjacent `Assistant/models` directory. Local data includes transcripts, marks, workflow instructions and approved project notes. The existing optional Claude cleanup and selected-text edit features remain separate and use your API key when enabled.

The African specialist models are downloadable. Their cards show Apache 2.0 metadata and also specify research use and separate commercial authorization. Resolve that conflict with Stargate Africa before any commercial release. No research model weights should be bundled with a distributed app. See the [speech evaluation](Speech-evaluation.md) for results and limitations.
