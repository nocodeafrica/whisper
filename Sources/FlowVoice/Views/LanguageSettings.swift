import SwiftUI

struct SpeechStatus: FlowSurface {
    let app: AppDelegate
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: "waveform").font(.system(size: 22)).foregroundStyle(Flow.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Fluid Speech Mini").heading(16)
                Text(state.isModelLoaded ? "English · On this Mac" :
                     state.isModelLoading ? "Preparing on-device speech…" : "English · Speech unavailable")
                    .font(.flow(13)).foregroundStyle(Flow.muted)
            }
            Spacer()
            if state.isModelLoading {
                ProgressView().controlSize(.small)
            } else if state.isModelLoaded {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Flow.green)
            } else {
                Button("Retry", action: app.prepareSpeech).buttonStyle(FlowButton())
                    .disabled(state.recordingState != .idle)
            }
        }
        .padding(16).background(.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Flow.line))
    }
}

struct LanguageSettings: FlowSurface {
    let app: AppDelegate
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("On-device speech").heading(19)
            SpeechStatus(app: app)
            if let error = state.modelError, !state.isModelLoaded {
                Text(error).font(.flow(12)).foregroundStyle(.red).textSelection(.enabled)
            }
            FlowNote(text: "New recordings use English recognition on this Mac. Earlier recordings and translations remain available in History.", icon: "lock.shield")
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
            Text("Structured briefs, meeting summaries and answers from your projects.").font(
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
