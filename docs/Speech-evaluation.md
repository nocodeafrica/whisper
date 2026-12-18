# Speech evaluation on this Mac

This is a development smoke test of FlowVoice 3.2. Three short utterances per language are enough to catch broken integrations and obvious mistakes. They cannot predict accuracy for a particular speaker, dialect, conversation or noisy room.

## What was tested

The first eleven rows use public [NCHLT speech test splits](https://huggingface.co/datasets/danielshaps/nchlt_speech_zul) from the same collection, using the three-letter ISO code for each language. The remaining rows use [AfriSpeech](https://huggingface.co/datasets/AfriSpeech/african-speech-ipa). Each recording was decoded to mono 16 kHz PCM. In the first available rows the test took three clips lasting about 2.5 to 6.6 seconds with at least three reference words. NCHLT clips marked as disfluent or containing typos were excluded. Sesotho used an offset of five due to a dataset server error. AfriSpeech used an offset of one and excluded references containing digits.

The comparison normalizes case, strips punctuation and collapses whitespace. Character errors are the total number of insertions, deletions and substitutions, including spaces, divided by total reference characters. Exact counts are utterances with identical normalized text. These are measurements of the selected speech decoder before translation. The specialist model publisher uses NCHLT in its own evaluations, so these clips may overlap its benchmark. Only the audio provided to the test was used. No personal recordings were inspected.

| Spoken language | First choice | Exact out of 3 | Character error |
| --- | --- | ---: | ---: |
| English | Whisper Small | 3 | 0% |
| Afrikaans | Omni | 1 | 8.6% |
| isiNdebele | Ukuzola | 1 | 6.8% |
| isiXhosa | Ukuzola | 3 | 0% |
| isiZulu | Ukuzola | 3 | 0% |
| Sepedi | Hleba | 3 | 0% |
| Sesotho | Hleba | 3 | 0% |
| Setswana | Hleba | 3 | 0% |
| siSwati | Ukuzola | 2 | 10.0% |
| Tshivenda | Hlevetela | 3 | 0% |
| Xitsonga | Hlevetela | 3 | 0% |
| Kiswahili | Omni | 1 | 2.1% |
| Chichewa | Omni | 0 | 6.8% |
| Chiyao | Omni | 0 | 22.1% |

Whisper Small returned 40% character error on these Afrikaans clips and 21.1% on Kiswahili. The separate [Fluister model](https://huggingface.co/StargateAfrica/Fluister-0.24B) with its Afrikaans decoder prefix returned 27.1%. This is why the first choices for those two languages use Omni. Whisper remains available. One siSwati reference was actually an English phrase. The specialist model missed it, illustrating the need for mixed-language testing.

## English and local drafting

One end-to-end test injected an isiZulu clip into the recorder, verified its saved original against the reference, checked that the English sentence expressed the time concept, and checked final history and temporary audio cleanup. This is a narrow functional check. Speaker review is still needed for translation quality. Qwen gave useful translations for several short examples, but mistranslated or misinterpreted portions of the Chichewa and Chiyao samples. Those two languages open for review by default.

[Vambo MORENA 1.5B Instruct](https://huggingface.co/vamboai/morena-1.5b-instruct-gguf) is a downloadable text model. The Q4_K_M test with the supplied prompt format produced empty output on one example and simulated tool calls on others. It is excluded from the app. [Botlhale](https://botlhale.ai/speech-apis/) advertises a speech API. We could not verify public speech weights there. No audio went to either company.

## Before wider distribution

Collect consented conversational recordings from different speakers for every language. Include switching between languages, real names, dates, numbers, overlapping speech, noisy rooms and long uninterrupted phrases. Measure transcription and translation separately, and have fluent speakers review the English for meaning. Verify screen capture and typing with macOS permissions on a clean Mac. Resolve the specialist model licensing described in the [Studio guide](Studio.md).
