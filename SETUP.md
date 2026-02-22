# FlowVoice — Setup Guide

A native macOS voice dictation app powered by **WhisperKit** (on-device speech-to-text) and **Claude** (text enhancement). A personal, open-source alternative to Wispr Flow.

## Requirements

- **macOS 14.0** (Sonoma) or later
- **Apple Silicon** Mac (M1/M2/M3/M4)
- **Xcode 15.0** or later
- **Anthropic API key** (for text enhancement features) — [Get one here](https://console.anthropic.com/settings/keys)

## Quick Setup (XcodeGen — Recommended)

1. **Install XcodeGen** (if you don't have it):
   ```bash
   brew install xcodegen
   ```

2. **Clone and generate the project**:
   ```bash
   git clone <this-repo> FlowVoice
   cd FlowVoice
   xcodegen generate
   ```

3. **Open in Xcode**:
   ```bash
   open FlowVoice.xcodeproj
   ```

4. **Build and run** (`Cmd + R`). The first run will download the WhisperKit model (~461 MB for Small).

5. **Grant permissions** when prompted:
   - **Microphone**: Required for voice input
   - **Accessibility**: Required for global hotkeys and text insertion
     - Go to: System Settings → Privacy & Security → Accessibility → Enable FlowVoice

6. **Set your Claude API key**: Click the menu bar icon → Settings → Enhancement tab → paste your API key.

## Manual Setup (Without XcodeGen)

1. Open Xcode → File → New → Project → macOS → App
2. Product Name: `FlowVoice`, Interface: SwiftUI, Language: Swift
3. Delete the default `ContentView.swift` and `FlowVoiceApp.swift` that Xcode creates
4. Drag all files from `Sources/FlowVoice/` into your Xcode project
5. Add WhisperKit dependency:
   - File → Add Package Dependencies
   - URL: `https://github.com/argmaxinc/WhisperKit`
   - Version: 0.9.0 or later
6. Configure the target:
   - Set Info.plist to `Sources/FlowVoice/Resources/Info.plist`
   - Set deployment target to macOS 14.0
   - Disable App Sandbox (Build Settings → search "sandbox" → set to NO)
   - Under Signing & Capabilities, select "Sign to Run Locally"
7. Build and run

## How to Use

### Dictation Mode
- **Push to Talk**: Hold the **Globe (Fn)** key, speak, release to transcribe
- **Toggle Mode**: Tap **Globe (Fn)** to start/stop recording (change in Settings → General)

### Command Mode
1. **Select text** in any application
2. Press **Globe (Fn) + C**
3. Speak your command (e.g., "make this more professional", "translate to Spanish", "summarize")
4. Release — the selected text is replaced with the transformed version

### Settings
- Click the waveform icon in the menu bar → Settings
- **General**: Choose activation mode, view hotkeys
- **Transcription**: Select Whisper model size, set language
- **Enhancement**: Set Claude API key, toggle features
- **Dictionary**: Add custom word corrections

## Architecture

```
FlowVoice/
├── App/
│   ├── FlowVoiceApp.swift      # @main entry point
│   ├── AppDelegate.swift       # Orchestrates everything
│   ├── AppState.swift          # Central observable state
│   └── AppCategory.swift       # App category enum for context-aware formatting
├── Audio/
│   └── AudioEngine.swift       # AVAudioEngine mic capture (16kHz mono)
├── Transcription/
│   ├── TranscriptionEngine.swift   # WhisperKit wrapper
│   └── ModelManager.swift          # Model download/management
├── Enhancement/
│   ├── ClaudeAPIClient.swift   # Anthropic Messages API client
│   └── TextEnhancer.swift      # Dictation cleanup + command execution
├── Input/
│   ├── HotkeyManager.swift     # Global hotkey via CGEvent tap
│   ├── TextInserter.swift      # Clipboard + Cmd+V insertion
│   └── ContextDetector.swift   # Detects focused app for context-aware formatting
├── Storage/
│   ├── PersonalDictionary.swift    # JSON-backed word corrections
│   └── SettingsManager.swift       # UserDefaults persistence
└── Views/
    ├── FloatingPanel.swift     # NSPanel recording indicator
    ├── SettingsView.swift      # Tabbed settings window
    └── MenuBarView.swift       # Menu bar dropdown
```

## Data Flow

```
     Hold Fn key
         │
         ▼
    ┌──────────┐     16kHz mono      ┌─────────────────┐
    │ AudioEngine│ ─────────────────► │ TranscriptionEngine │
    │ (AVAudio)  │     Float32 PCM    │ (WhisperKit/local) │
    └──────────┘                      └────────┬──────────┘
                                               │ raw transcript
                                               ▼
                                    ┌──────────────────┐
                                    │  PersonalDictionary │
                                    │  (local corrections)│
                                    └────────┬──────────┘
                                             │ corrected text
                                             ▼
                                    ┌──────────────────┐
                                    │  TextEnhancer     │
                                    │  (Claude API)     │
                                    │  • filler removal  │
                                    │  • course correction│
                                    │  • context formatting│
                                    └────────┬──────────┘
                                             │ enhanced text
                                             ▼
                                    ┌──────────────────┐
                                    │  TextInserter     │
                                    │  (Clipboard+Cmd+V)│
                                    └──────────────────┘
```

## Privacy

- **Audio never leaves your device** — WhisperKit runs entirely on your Mac's Apple Silicon
- **Only text** is sent to the Claude API for enhancement (and only if you enable it)
- No telemetry, no analytics, no data collection
- Personal dictionary stored locally in `~/Library/Application Support/FlowVoice/`

## Cost

With Claude Haiku for text enhancement:
- ~$0.25 per million input tokens
- A typical dictation is ~100-300 tokens
- **100 dictations/day ≈ $0.01/day ≈ $0.30/month**
- Compare to Wispr Flow at $15/month

## Troubleshooting

### "Failed to create event tap"
Grant Accessibility permission: System Settings → Privacy & Security → Accessibility → Enable FlowVoice

### Model download stalls
WhisperKit downloads models from Hugging Face. Ensure you have internet access. Models are cached after first download.

### No text inserted after dictation
Ensure Accessibility permission is granted. FlowVoice uses simulated Cmd+V to paste text.

### Globe (Fn) key triggers emoji picker
On newer Macs, the Globe key defaults to the emoji picker. Change it:
System Settings → Keyboard → "Press Globe key to" → "Do Nothing"
