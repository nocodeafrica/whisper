# FlowVoice for Mac

FlowVoice runs WhisperKit on an Apple silicon Mac with macOS 14 or later. Dictation, history, dictionary corrections and spoken punctuation work without an API key. Optional text cleanup and edits use Claude.

For the private 3.2 build, see [Studio, African speech packs and English translation](docs/Studio.md). The following guide describes the public 3.1 release.

## Run the app

1. Open FlowVoice. The main window, menu bar icon and floating recorder share the same dictation session.
2. Allow microphone access for speech capture. Allow Accessibility for global shortcuts and insertion. Both settings are under System Settings → Privacy & Security.
3. Wait for **Ready to dictate**. The first use of a model can take a few minutes. In **Settings → Transcription**, select a model to load it. FlowVoice reuses local downloads.
4. In another app, place the cursor in a text field, hold **fn**, speak and release. Briefly tap **left Control** to start or finish hands-free recording. **Esc** discards a short dictation. From ten seconds onward it keeps a draft without inserting text. To use fn, set **Press Globe key to** to **Do Nothing** in System Settings → Keyboard, or choose a different shortcut in **Shortcuts**.
5. For a standalone note, click **Start dictation** on Home, then **Finish**. The result appears in History. Open a row to edit or copy the text. If you switch apps before insertion, FlowVoice keeps the dictation in History.

## Live transcription and recovery

- Drag the floating recorder by its waveform or timer. FlowVoice remembers where you left it. Right-click and choose **Reset recorder position**, or use **Settings → General → Reset position**.
- Click the waveform while recording to see **Live transcript** on Home. Whisper works in sections of about 3 to 7 seconds, looking for a pause or word boundary. The view shows how far it has saved. You can pause automatic scrolling and copy the words so far. **Finish** processes the tail and any backlog, retries missing sections and saves one transcript to History. Only the final result can be inserted into another app.
- For meetings, start from Home. FlowVoice records the selected microphone. It does not capture system audio separately. By default, recordings of one minute or more skip voice commands, dictionary changes and Claude cleanup so a spoken phrase like “scratch that” cannot erase part of the conversation. Turn off **Settings → Transcription → Keep conversations verbatim** to apply normal dictation formatting to longer recordings too.
- If the app quits, the microphone disconnects or transcription fails, look for **Unfinished recordings** on Home or History. Choose **Finish** or **Retry** to complete the transcript using the selected model. Saved sections are reused. Recovery saves text locally without cleanup or automatic insertion. You can copy the available text, export audio as a WAV file or explicitly discard the draft.
- Temporary audio and transcript checkpoints are stored under `~/Library/Application Support/FlowVoice/Recovery` and excluded from backups. Audio uses about 115 MB per hour (16 kHz mono, 16-bit PCM). FlowVoice requests a disk sync every second and at the end of capture. An abrupt interruption can lose the latest unwritten audio. Temporary files are removed after a successful History save or when you discard a recording. Exported WAV files remain where you saved them.

## Find your way around

- **⌘K** searches dictations, dictionary entries and pages. **⌘1**, **⌘2** and **⌘3** open Home, History and Dictionary. **⌘,** opens Settings.
- **History** filters by source app, text and pins. The sidebar counts words in successful dictations for today and the preceding six calendar days.
- **Dictionary** saves whole-word and phrase corrections locally. Try a phrase to check the result.
- **Voice commands** demonstrates local formatting and selected-text edits. For voice edits, select text, hold your push-to-talk key, press C, speak an instruction and release the hold key.
- **Appearance** controls the recorder waveform and color. **Previous look** restores a saved pre-upgrade style. **Reset appearance** selects Silk and Ember.
- **Settings → General** controls the input device, language, first name and floating recorder. Closing the main window leaves the app running. Reopen it from the Dock or menu bar.
- **Settings → Enhancement** manages the Anthropic API key. With a key and cleanup enabled, FlowVoice sends text and dictionary entries to Claude, including app context when enabled. Voice edits send selected text and a spoken instruction as text. Audio stays on the Mac. Remove the API key to use only on-device features. The existing app stores the key in local user preferences.

## Build, test and install

Use Xcode with the Swift toolchain. The release script uses Swift Package Manager and the checked-in dependency versions. For Xcode development, open the included project. After adding source or resource files, use `xcodegen generate` to refresh it.

```sh
swift test --disable-automatic-resolution -j 6
bash scripts/package-app.sh --stage-only
```

The staged app is at `.build/FlowVoice.app`. The script uses the local **FlowVoice Dev** signing identity when available. Ad hoc signatures can require new macOS permission grants. For a full local test with the Whisper Small model already installed, run the following in a Mac desktop session. It uses the sample WAV from the pinned WhisperKit checkout and temporary history.

```sh
FLOWVOICE_SPEECH_TEST=1 FLOWVOICE_SNAPSHOTS="$PWD/.build/native-previews" \
    swift test --disable-automatic-resolution -j 6
```

To compare locally installed models using the same short speech samples, or to process an hour of repeated speech with Small, use these opt-in checks. Both use test recordings.

```sh
FLOWVOICE_BENCHMARK=small,medium swift test --disable-automatic-resolution -j 6 --filter SpeechBenchmarkTests
FLOWVOICE_HOUR=1 swift test --disable-automatic-resolution -j 6 --filter LiveTranscriptionTests.testHourOfRealSpeech
```

Finish any active dictation before installing. Installation archives the previous app as a timestamped ZIP, checks that archive, asks the installed copy to quit and verifies the replacement. The backup contains the app bundle. History, preferences, dictionary and models stay in their existing locations.

```sh
FLOWVOICE_BACKUP_DIR="$HOME/Downloads/FlowVoice Backups" bash scripts/package-app.sh --install-staged
open /Applications/FlowVoice.app
```

To roll back, quit FlowVoice, unzip the saved app and replace the copy in Applications. Reopen that copy.
