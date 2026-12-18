import SwiftUI

struct WorkspaceView: FlowSurface {
    let app: AppDelegate
    @State private var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var viewState = state
        GeometryReader { proxy in
            let narrow = compact || proxy.size.width < 930
            HStack(spacing: 0) {
                Sidebar(app: app, compact: narrow, toggle: { compact.toggle() })
                    .frame(width: narrow ? 98 : min(233, proxy.size.width * 0.212))
                    .background(Flow.side)
                Rectangle().fill(Flow.line).frame(width: 1)
                ScrollView {
                    content
                        .padding(.horizontal, min(43, proxy.size.width * 0.038)).padding(.bottom, 22)
                        .frame(maxWidth: 1080)
                        .frame(maxWidth: .infinity)
                }
                .id(state.page)
                .scrollIndicators(.automatic)
                .background(Flow.paper)
                .overlay(alignment: .bottom) {
                    if let message = state.notice {
                        Text(message).font(.flow(13, .medium)).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            .background(Flow.coal, in: Capsule()).shadow(radius: 7, y: 3)
                            .padding(18).transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: state.notice)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: compact)
        }
        .frame(minWidth: 778, minHeight: 560)
        .ignoresSafeArea()
        .sheet(item: $viewState.sheet) { item in
            Group {
                switch item {
                case .search: SearchSheet(app: app)
                case .record(let record): TranscriptEditor(app: app, record: record)
                case .week: WeekDetail(app: app)
                case .word(let key): WordEditor(app: app, key: key)
                case .testPhrase: DictionaryTest(app: app)
                case .shortcut(let hold): ShortcutSheet(app: app, hold: hold)
                }
            }.padding(25).background(Flow.paper).flowTheme()
        }
        .flowTheme()
    }

    @ViewBuilder var content: some View {
        switch state.page {
        case .home: HomeView(app: app)
        case .studio: StudioView(app: app)
        case .history: HistoryView(app: app)
        case .dictionary: DictionaryView(app: app)
        case .commands: VoiceCommands(app: app)
        case .appearance: AppearanceView(app: app)
        case .shortcuts: ShortcutsView(app: app)
        case .settings: SettingsView(app: app)
        }
    }
}

private struct Sidebar: FlowSurface {
    let app: AppDelegate
    let compact: Bool
    let toggle: () -> Void
    @State private var modelPickerOpen = false
    var body: some View {
        GeometryReader { geometry in
            let roomy = geometry.size.height >= 690
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    if !compact {
                        FlowIcon("sidebar.left", "Collapse sidebar", action: toggle).foregroundStyle(Flow.muted)
                    }
                }.frame(height: 48)
                Button(action: { if compact { toggle() } else { app.open(.home) } }) {
                    HStack(spacing: 9) {
                        FlowMark(size: 34).foregroundStyle(Flow.orange)
                        if !compact { Text("FlowVoice").font(.flow(22, .bold)).tracking(-1) }
                    }.padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
                }.help(compact ? "Expand sidebar" : "Home")
                    .padding(.top, roomy ? 14 : 4).padding(.bottom, roomy ? 28 : 14)
                ForEach(FlowPage.allCases.dropLast(3)) { link($0, roomy) }
                Spacer(minLength: 8)
                if !compact && geometry.size.height >= (roomy ? 718 : 662) {
                    Button {
                        state.sheet = .week
                    } label: {
                        WeekSummary(app: app).padding(12)
                    }.buttonStyle(FlatButton()).padding(.bottom, roomy ? 17 : 6)
                }
                ForEach(FlowPage.allCases.suffix(3)) { link($0, roomy) }
                Divider().padding(.vertical, roomy ? 15 : 8)
                Button {
                    if SpeechPack.pack(state.language) != nil {
                        app.settings(.languages)
                    } else {
                        modelPickerOpen = true
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "cpu").font(.system(size: 17)).foregroundStyle(Flow.text)
                            .frame(width: 34, height: 34).background(.white, in: RoundedRectangle(cornerRadius: 9))
                            .shadow(color: .black.opacity(0.07), radius: 2, y: 1)
                        if !compact {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(SpeechPack.pack(state.language)?.title ?? "Whisper \(state.selectedModel.title)")
                                    .font(.flow(13, .semibold)).lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                HStack(spacing: 6) {
                                    StatusDot(
                                        color: state.isModelLoaded && !state.studio.region.missing(state.language)
                                            ? Flow.green : Flow.orange)
                                    Text(
                                        state.studio.region.missing(state.language)
                                            ? "Setup needed"
                                            : state.isModelLoaded
                                                ? "On device" : state.isModelDownloading ? "Loading…" : "Unavailable"
                                    )
                                    .font(.flow(11.5)).foregroundStyle(Flow.muted)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11)).foregroundStyle(
                                Flow.muted)
                        }
                    }.padding(8).frame(maxWidth: .infinity)
                }.buttonStyle(FlatButton()).accessibilityLabel("Choose model")
                    .popover(isPresented: $modelPickerOpen, arrowEdge: .trailing) {
                        ModelPicker(app: app, close: { modelPickerOpen = false }).flowTheme()
                    }
                    .padding(.bottom, roomy ? 15 : 9)
            }.padding(.horizontal, 15)
        }
    }

    func link(_ page: FlowPage, _ roomy: Bool) -> some View {
        let current = state.page == page
        return Button {
            app.open(page)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: page.icon).font(.system(size: 16, weight: current ? .semibold : .regular))
                    .foregroundStyle(current ? Flow.orange : Flow.text).frame(width: 20)
                if !compact {
                    Text(page.rawValue).font(.flow(14, current ? .semibold : .medium)).tracking(-0.3)
                    Spacer(minLength: 0)
                    if page == .settings { Text("⌘ ,").font(.system(size: 12)).foregroundStyle(Flow.muted) }
                }
            }.padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: roomy ? 40 : 35)
                .foregroundStyle(current ? Flow.ink : Flow.text)
                .background(current ? .white : .clear, in: RoundedRectangle(cornerRadius: 10))
                .shadow(color: .black.opacity(current ? 0.09 : 0), radius: 2, y: 1)
        }.buttonStyle(FlatButton()).padding(.bottom, roomy ? 4 : 2).help(page.rawValue).accessibilityLabel(
            page.rawValue)
    }
}

struct WeekDay: Identifiable {
    var id: Date
    var words: Int
    static func counts(_ rows: [TranscriptionRecord], now: Date, calendar: Calendar = .current) -> [WeekDay] {
        let today = calendar.startOfDay(for: now)
        var days = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.map {
            WeekDay(id: $0, words: 0)
        }
        guard let first = days.first?.id else { return [] }
        for row in rows where row.date >= first && row.date <= now && row.status == .success {
            let day = calendar.startOfDay(for: row.date)
            if let index = days.firstIndex(where: { $0.id == day }) {
                days[index].words += row.text.split(whereSeparator: \.isWhitespace).count
            }
        }
        return days
    }
}

private struct WeekSummary: FlowSurface {
    let app: AppDelegate
    var expanded = false
    var body: some View {
        TimelineView(.everyMinute) { _ in
            // The timeline's date is rounded down to the minute. Count new
            // dictations immediately, even those saved within this minute.
            let now = Date()
            let days = WeekDay.counts(store?.sinceLastWeek(now: now) ?? [], now: now)
            let peak = max(1, days.map(\.words).max() ?? 0)
            VStack(alignment: .leading, spacing: 6) {
                if !expanded {
                    HStack {
                        Text("Last 7 days")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }.font(.flow(12, .medium)).foregroundStyle(Flow.muted)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(days.reduce(0) { $0 + $1.words }.formatted()).heading(24)
                    Text("words").font(.flow(13)).foregroundStyle(Flow.muted)
                }
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(days) { day in
                        VStack(spacing: 6) {
                            if expanded { Text(day.words.formatted()).font(.flow(12, .medium)) }
                            RoundedRectangle(cornerRadius: 3)
                                .fill(
                                    day.words == 0
                                        ? Flow.line : day.id == days.last?.id ? Flow.orange : Color(hex: "#FFA683")
                                )
                                .frame(height: max(3, (expanded ? 112 : 38) * CGFloat(day.words) / CGFloat(peak)))
                            Text(day.id, format: .dateTime.weekday(expanded ? .abbreviated : .narrow))
                                .font(.flow(expanded ? 12 : 10)).foregroundStyle(Flow.muted)
                        }.frame(maxWidth: .infinity)
                            .help("\(day.words) words")
                    }
                }.frame(height: expanded ? 160 : 58, alignment: .bottom)
            }
        }
    }
}

struct WeekDetail: FlowSurface {
    let app: AppDelegate
    var body: some View {
        VStack(spacing: 20) {
            SheetTitle(title: "Last 7 days")
            WeekSummary(app: app, expanded: true)
            Button("View history") { app.open(.history) }.buttonStyle(FlowButton(primary: true))
        }.frame(width: 410)
    }
}

struct SheetTitle: View {
    let title: String
    @Environment(\.dismiss) var dismiss
    var body: some View {
        HStack {
            Text(title).heading(20)
            Spacer()
            FlowIcon("xmark", "Close", size: 13) { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }
}
