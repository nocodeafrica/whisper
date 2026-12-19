import CoreText
import SwiftUI

enum FlowPage: String, CaseIterable, Identifiable {
    case home = "Home"
    case studio = "Studio"
    case history = "History"
    case dictionary = "Dictionary"
    case commands = "Voice commands"
    case appearance = "Appearance"
    case shortcuts = "Shortcuts"
    case settings = "Settings"
    var id: Self { self }
    var icon: String {
        switch self {
        case .home: return "house"
        case .studio: return "square.and.pencil"
        case .history: return "clock.arrow.circlepath"
        case .dictionary: return "book"
        case .commands: return "command"
        case .appearance: return "paintpalette"
        case .shortcuts: return "keyboard"
        case .settings: return "gearshape"
        }
    }
}

enum SettingsTab: String, CaseIterable {
    case general = "General"
    case transcription = "Speech"
    case assistant = "Assistant"
    case enhancement = "Enhancement"
}
enum FlowSheet: Identifiable {
    case search, week
    case record(TranscriptionRecord)
    case word(String?)
    case testPhrase
    case shortcut(hold: Bool)
    var id: String {
        switch self {
        case .search: return "search"
        case .week: return "week"
        case .record(let row): return row.id.uuidString
        case .word(let key): return "word:" + (key ?? "")
        case .testPhrase: return "test"
        case .shortcut: return "shortcut"
        }
    }
}

extension CustomHotkey {
    var keyLabel: String { keyCode == 63 && isModifierOnly ? "fn" : shortLabel }
    func conflicts(with other: Self) -> Bool {
        keyCode == other.keyCode && isModifierOnly == other.isModifierOnly
            && (modifierFlags == other.modifierFlags
                || modifierFlags & other.modifierFlags == min(modifierFlags, other.modifierFlags))
    }
}

enum Flow {
    static let orange = Color(hex: "#FA5425")
    static let paper = Color(hex: "#FDFCFA")
    static let side = Color(hex: "#F5F2EE")
    static let ink = Color(hex: "#21201F")
    static let text = Color(hex: "#514F4C")
    static let muted = Color(hex: "#75716D")
    static let line = Color(hex: "#E8E6E2")
    static let gray = Color(hex: "#F2F1EF")
    static let coal = Color(hex: "#1B1A1A")
    static let green = Color(hex: "#38BF7B")
    static let languages =
        [
            ("en", "English"), ("auto", "Auto-detect"), ("fr", "French"), ("de", "German"),
            ("it", "Italian"), ("ja", "Japanese"), ("ko", "Korean"), ("pt", "Portuguese"),
            ("es", "Spanish"), ("zh", "Chinese"), ("af", "Afrikaans"), ("sw", "Kiswahili"),
        ]
            + [("zu", "isiZulu"), ("xh", "isiXhosa"), ("nr", "isiNdebele"), ("ss", "siSwati"),
               ("nso", "Sepedi"), ("st", "Sesotho"), ("tn", "Setswana"), ("ts", "Xitsonga"), ("ve", "Tshivenda"),
               ("ny", "Chichewa"), ("yao", "Chiyao"), ("zu-omni", "isiZulu"), ("xh-omni", "isiXhosa"),
               ("nso-omni", "Sepedi"), ("tn-omni", "Setswana"), ("ts-omni", "Xitsonga"),
               ("sw-omni", "Kiswahili"), ("af-omni", "Afrikaans")]
    static func languageName(_ code: String) -> String { languages.first(where: { $0.0 == code })?.1 ?? code }

    static func registerFont() {
        #if SWIFT_PACKAGE
            // SwiftPM's generated Bundle.module also looks in the developer's
            // build folder. A packaged app must be self-contained.
            let bundle =
                Bundle.main.bundleURL.pathExtension == "app"
                ? Bundle.main.url(forResource: "FlowVoice_FlowVoice", withExtension: "bundle").flatMap(
                    Bundle.init(url:)) ?? Bundle.main
                : Bundle.module
        #else
            let bundle = Bundle.main
        #endif
        if let url = bundle.url(forResource: "Geist", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func duration(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

extension Font {
    static func flow(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .custom("Geist-Regular", fixedSize: size).weight(weight)
    }
}
extension View {
    func heading(_ size: CGFloat = 19) -> some View {
        font(.flow(size, .semibold)).tracking(-size * 0.039)
    }
    func flowTheme() -> some View {
        font(.flow(14)).foregroundStyle(Flow.ink).tint(Flow.orange)
            .buttonStyle(.plain).environment(\.colorScheme, .light)
    }
    func flowField() -> some View {
        textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 38)
            .background(.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Flow.line))
    }
    func flowMenu(indicator: Bool = false) -> some View {
        menuStyle(.borderlessButton).menuIndicator(indicator ? .visible : .hidden).fixedSize()
    }
}

@MainActor protocol FlowSurface: View { var app: AppDelegate { get } }
extension FlowSurface {
    var state: AppState { app.appState }
    var store: HistoryStore? { state.historyStore }
}

struct FlowMark: View {
    var size: CGFloat = 32
    var body: some View {
        Canvas { ctx, s in
            let h: [CGFloat] = [6, 16, 28, 13, 6]
            for i in h.indices {
                var path = Path()
                let x = CGFloat(i * 7 + 4)
                path.move(to: CGPoint(x: x + h[i] * 0.095, y: 18 - h[i] * 0.5))
                path.addLine(to: CGPoint(x: x - h[i] * 0.095, y: 18 + h[i] * 0.5))
                let transform = CGAffineTransform(scaleX: s.width / 36, y: s.height / 36)
                ctx.stroke(
                    path.applying(transform), with: .foreground,
                    style: StrokeStyle(lineWidth: s.width * 0.128, lineCap: .round))
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct FlowButton: ButtonStyle {
    var primary = false
    var record = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let radius: CGFloat = record ? 24 : 10
        configuration.label.font(.flow(record ? 14 : 13.5, .semibold))
            .foregroundStyle(primary ? .white : Flow.ink)
            .padding(.horizontal, record ? 20 : 14).frame(height: record ? 43 : 36)
            .background(
                LinearGradient(
                    colors: primary ? [Color(hex: "#FF6938"), Color(hex: "#FA4A19")] : [.white, .white],
                    startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: radius)
            )
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(primary ? .white.opacity(0.18) : Flow.line))
            .shadow(color: (primary ? Flow.orange : .black).opacity(primary ? 0.15 : 0.045), radius: 3, y: 2)
            .opacity(!enabled ? 0.46 : configuration.isPressed ? 0.76 : 1)
            .contentShape(Rectangle())
    }
}
struct FlatButton: ButtonStyle {
    var dark = false
    func makeBody(configuration: Configuration) -> some View {
        HoverFill(pressed: configuration.isPressed, dark: dark) { configuration.label }
    }
}
struct HoverFill<Content: View>: View {
    var pressed = false
    var dark = false
    @ViewBuilder let content: Content
    @State private var hover = false
    var body: some View {
        content.contentShape(Rectangle())
            .background(
                (dark ? Color.white : .black).opacity(pressed ? 0.13 : hover ? (dark ? 0.1 : 0.045) : 0),
                in: RoundedRectangle(cornerRadius: 9)
            )
            .onHover { hover = $0 }
    }
}
struct FlowIcon: View {
    let symbol: String
    let label: String
    var size: CGFloat = 15
    var dark = false
    let action: () -> Void
    init(_ symbol: String, _ label: String, size: CGFloat = 15, dark: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.size = size
        self.dark = dark
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium)).frame(width: 30, height: 30)
        }.buttonStyle(FlatButton(dark: dark)).help(label).accessibilityLabel(label)
    }
}
struct StatusDot: View {
    var color = Flow.green
    var body: some View { Circle().fill(color).frame(width: 7, height: 7) }
}
struct KeyCap: View {
    let key: String
    var dark = false
    var body: some View {
        Text(key).font(.flow(12, .medium)).padding(.horizontal, 6).padding(.vertical, 3)
            .background(.white.opacity(dark ? 0.09 : 1), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(dark ? .white.opacity(0.22) : Flow.line))
    }
}
struct FlowHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack {
            Text(title).heading(28)
            Spacer()
            trailing
        }.frame(height: 90)
    }
}
struct SearchButton: FlowSurface {
    let app: AppDelegate
    var body: some View {
        Button {
            state.sheet = .search
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                Text("Search")
                Spacer()
                Text("⌘ K").font(.system(size: 11, weight: .medium))
            }.padding(.horizontal, 12).frame(width: 172, height: 35)
                .background(Flow.gray, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(FlatButton()).font(.flow(13)).foregroundStyle(Flow.muted).help("Search FlowVoice")
    }
}
struct FlowNote: View {
    let text: String
    var icon = "info.circle"
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
            Text(text).font(.flow(13)).fixedSize(horizontal: false, vertical: true)
            Spacer()
        }.foregroundStyle(Flow.text).padding(14).background(Flow.gray, in: RoundedRectangle(cornerRadius: 12))
    }
}
