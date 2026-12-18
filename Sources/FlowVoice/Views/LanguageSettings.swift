import SwiftUI

struct LanguageSettings: FlowSurface {
    let app: AppDelegate
    @State private var choice: SpeechPack?
    var body: some View {
        @Bindable var studio = state.studio
        let manager = studio.region
        VStack(alignment: .leading, spacing: 0) {
            Text("Speak in your language").heading(19)
            PreferenceRow(
                title: "Spoken language",
                detail: "Choose your language here or on Home. Alternative models are under Other speech models."
            ) {
                LanguagePicker(app: app).disabled(state.isProcessing)
            }
            Divider()
            PreferenceRow(
                title: "Translate to English",
                detail:
                    "Keep both versions in History. Short dictations type the English version when the original text field still has focus."
            ) {
                Toggle("Translate to English", isOn: $studio.library.translate).toggleStyle(.switch).labelsHidden()
            }
            if studio.library.translate && !studio.activeWriter {
                Button("Set up the local assistant to translate", systemImage: "arrow.right.circle") {
                    app.settings(.assistant)
                }
                .foregroundStyle(Flow.orange)
            }
            if studio.library.translate {
                PreferenceRow(
                    title: "Review experimental translations",
                    detail: "Open Chichewa and Chiyao in History for review before inserting English."
                ) {
                    Toggle("Review first", isOn: $studio.library.reviewExperimental).labelsHidden().toggleStyle(.switch)
                }
            }
            Text("African speech packs").heading(17).padding(.top, 22)
            Text("Choose a pack, then select your language above. Recognition stays on your Mac.")
                .font(.flow(13)).foregroundStyle(Flow.muted).padding(.top, 6)
            ForEach(SpeechPack.allCases) { pack in
                let installed = manager.ready.contains(pack)
                PreferenceRow(
                    title: pack.title + (pack == .omni ? " · Experimental" : " · Research"),
                    detail: pack.languages.map(\.1).joined(separator: ", ")
                ) {
                    if manager.loading == pack {
                        ProgressView().controlSize(.small)
                        Button("Cancel") { manager.download?.cancel() }.buttonStyle(FlowButton())
                    } else if installed {
                        Menu {
                            ForEach(pack.languages, id: \.0) { item in
                                Button(item.1) { state.language = item.0 }
                            }
                        } label: {
                            Label("Installed", systemImage: "checkmark.circle").foregroundStyle(Flow.text)
                        }.flowMenu(indicator: true).disabled(state.recordingState != .idle)
                    } else {
                        Button(pack.size, systemImage: "arrow.down.circle") { choice = pack }.buttonStyle(FlowButton())
                            .disabled(manager.loading != nil)
                    }
                }
                Divider()
            }
            if let message = manager.failure {
                FlowNote(text: message, icon: "exclamationmark.triangle").padding(.top, 10)
            }
            if RegionalDecoder.cli == nil {
                Text(
                    "The research packs require whisper.cpp 1.9.2 or newer. Install with Homebrew using brew install whisper-cpp."
                ).textSelection(.enabled).padding(.top, 12)
            }
            FlowNote(
                text:
                    "Meta’s model detects the language automatically. Chiyao and Chichewa can have spelling and word-boundary errors. The other packs recognize related languages together. Check names and numbers before sharing.",
                icon: "waveform"
            )
            .padding(.top, 14)
            Text("Stargate Africa describes its packs as research releases. Get permission before commercial use.")
                .font(.flow(12)).foregroundStyle(Flow.muted).padding(.top, 12)
        }.alert(item: $choice) { pack in
            Alert(
                title: Text("Download \(pack.title)?"),
                message: Text(
                    "\(pack.size) from Hugging Face. "
                        + (pack == .omni
                            ? "Experimental local recognition. Check the transcript before using it."
                            : "For private evaluation. Stargate Africa requires permission for commercial use.")),
                primaryButton: .default(Text("Download")) { manager.install(pack) }, secondaryButton: .cancel())
        }
    }
}

struct AssistantSettings: FlowSurface {
    let app: AppDelegate
    var body: some View {
        @Bindable var studio = state.studio
        let writer = studio.writer
        VStack(alignment: .leading, spacing: 0) {
            Text("Local assistant").heading(20)
            Text("English translations, structured briefs, meeting summaries and answers from your projects.").font(
                .flow(14)
            ).foregroundStyle(Flow.muted).padding(.vertical, 10)
            HStack(spacing: 15) {
                Image(systemName: "cpu").font(.system(size: 24)).foregroundStyle(Flow.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Qwen 3.5 · 4B").heading(16)
                    Text(
                        writer.downloading
                            ? "Downloading and verifying…"
                            : writer.installed ? "Installed on this Mac" : "3.3 GB · Runs with Ollama"
                    ).font(.flow(13)).foregroundStyle(Flow.muted)
                }
                Spacer()
                if LocalWriter.executable == nil {
                    Link("Get Ollama", destination: URL(string: "https://ollama.com/download/mac")!).foregroundStyle(
                        Flow.orange)
                } else if writer.downloading {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { writer.cancelDownload() }.buttonStyle(FlowButton())
                } else if writer.installed {
                    Toggle("Use assistant", isOn: $studio.library.useWriter).toggleStyle(.switch)
                } else {
                    Button("Download model", systemImage: "arrow.down.circle") { writer.install() }.buttonStyle(
                        FlowButton(primary: true))
                }
            }.padding(20).background(.white, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Flow.line)).padding(.vertical, 14)
            if let message = writer.message { Text(message).foregroundStyle(Flow.muted).padding(.bottom, 14) }
            FlowNote(
                text:
                    "FlowVoice starts its own local Ollama process with cloud features disabled. Generated text can be wrong. Review it against the saved original.",
                icon: "lock.shield")
            PreferenceRow(
                title: "Automatic English",
                detail: "Translate after the original is safely saved. English dictation needs no translation."
            ) {
                Toggle("Automatic English", isOn: $studio.library.translate).toggleStyle(.switch).labelsHidden()
            }
            Divider()
            PreferenceRow(
                title: "Project memory",
                detail:
                    "Use only the selected project’s approved notes in briefs. Open Studio to add, review or forget them."
            ) {
                Toggle("Project memory", isOn: $studio.library.memory).toggleStyle(.switch).labelsHidden()
            }
            Divider()
            Text(
                "Without the model, you still get on-device speech, annotated images, project notes, meeting flags and editable outlines. The older Claude cleanup option remains separate under Enhancement."
            )
            .font(.flow(13)).foregroundStyle(Flow.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
        }
    }
}
