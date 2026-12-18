import Foundation
import Observation

enum RecordingPurpose: String, CaseIterable, Codable, Identifiable {
    case dictate = "Dictate"
    case builder = "Builder"
    case point = "Speak & point"
    case meeting = "Meeting"
    case workflow = "Workflow"
    var id: Self { self }
    var icon: String {
        switch self {
        case .dictate: "waveform"
        case .builder: "hammer"
        case .point: "cursorarrow.rays"
        case .meeting: "person.2"
        case .workflow: "square.stack.3d.up"
        }
    }
    var hint: String {
        switch self {
        case .dictate: "Speak to type in the active app."
        case .builder: "Talk through your idea. Review the brief before sharing."
        case .point: "Press ⌘⇧P while recording to mark the area under the pointer."
        case .meeting: "Watch decisions, commitments and open questions as you speak."
        case .workflow: "Turn a recording into a draft with a saved workflow."
        }
    }
}

struct Recipe: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var instructions: String
    static let starters = [
        Recipe(
            name: "Bug report",
            instructions:
                "Write a bug report with a short title, steps to reproduce, expected and actual behaviour, evidence and a regression test."
        ),
        Recipe(
            name: "Client proposal",
            instructions:
                "Prepare a client proposal with scope, deliverables, exclusions, timeline, approved pricing and next steps. Mark missing commercial terms as open questions."
        ),
        Recipe(
            name: "Developer brief",
            instructions:
                "Brief an engineer on the objective, key requirements, things to preserve, risks and acceptance tests."),
        Recipe(
            name: "Sales call",
            instructions:
                "Prepare CRM notes with contact, opportunity, objections, next action, owner and follow-up date. Include a draft follow-up email."
        ),
        Recipe(
            name: "Capture an idea",
            instructions:
                "Give the idea a name and category. Explain the problem, the idea, related project decisions and a small experiment."
        ),
    ]
}

struct ProjectFact: Identifiable, Codable, Equatable {
    var id = UUID()
    var topic: String
    var detail: String
    var date = Date()
    var supersedes: UUID?
    var source: UUID?
}

struct VoiceProject: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var facts: [ProjectFact] = []
    var current: [ProjectFact] {
        let replaced = Set(facts.compactMap(\.supersedes))
        return facts.filter { !replaced.contains($0.id) }.sorted { $0.date > $1.date }
    }
    mutating func remember(_ topic: String, detail: String, source: UUID? = nil) {
        let title = topic.trimmed
        let value = detail.trimmed
        guard !title.isEmpty, !value.isEmpty else { return }
        let old = current.first { $0.topic.localizedCaseInsensitiveCompare(title) == .orderedSame }
        guard old?.detail != value else { return }
        facts.append(ProjectFact(topic: title, detail: value, supersedes: old?.id, source: source))
    }

    func context(for text: String) -> String {
        let query: Set<Substring> = Set(
            text.lowercased().split(whereSeparator: { !$0.isLetter }).filter { $0.count > 2 })
        func score(_ fact: ProjectFact) -> Int {
            let words = (fact.topic + " " + fact.detail).lowercased().split(whereSeparator: { !$0.isLetter })
            return Set(words).intersection(query).count
        }
        return current.sorted { score($0) > score($1) }.prefix(12)
            .map { "\($0.topic) • \($0.detail.prefix(650))" }.joined(separator: "\n").prefixString(4000)
    }
}

struct SessionPlan: Codable, Equatable {
    var purpose: RecordingPurpose
    var translate: Bool
    var project: UUID?
    var recipe: Recipe?
    var title: String { recipe?.name ?? purpose.rawValue }
}

extension Recipe {
    // Only workflow instructions are portable. Private project notes stay on this Mac.
    static func imported(_ data: Data) throws -> Recipe {
        guard data.count <= 32_768, let item = try? JSONDecoder().decode(Self.self, from: data),
            !item.name.trimmed.isEmpty, item.name.count <= 70,
            !item.instructions.trimmed.isEmpty, item.instructions.count <= 6000
        else { throw StudioError.invalidShare }
        return Recipe(name: item.name.trimmed, instructions: item.instructions.trimmed)
    }
}

struct StudioLibrary: Codable {
    var projects = [VoiceProject(name: "Personal")]
    var selectedProject: UUID?
    var recipes = Recipe.starters
    var selectedRecipe: UUID?
    var memory = false
    var translate = false
    var useWriter = true
    var reviewExperimental = true
}

enum StudioTab: String, CaseIterable {
    case create = "Create"
    case memory = "Memory"
    case workflows = "Workflows"
}

@MainActor @Observable final class Studio {
    let defaults: UserDefaults
    private static let key = "FlowVoice.studio.v1"
    var library: StudioLibrary {
        didSet { if let data = try? JSONEncoder().encode(library) { defaults.set(data, forKey: Self.key) } }
    }
    // Screen capture and meeting mode must never remain armed after relaunch.
    var purpose: RecordingPurpose = .dictate
    var tab: StudioTab = .create
    var processing = Set<UUID>()
    var failures = [UUID: String]()
    var points = [PointFrame]()
    var writer = LocalWriter()
    var activeWriter: Bool { library.useWriter && writer.installed }
    var marking = false
    var pointerTrail: [CGPoint] = []
    var live = MeetingNotes()
    var english = EnglishProgress()
    var liveTask: Task<Void, Never>?
    var lastAnalysis = 0
    var liveWarning = false
    var lastMeetingPart = 0
    var meetingGoal = ""
    var newTopic = ""
    var newDetail = ""
    var newSource: UUID?
    var region = RegionalModels()
    var project: VoiceProject {
        library.projects.first { $0.id == library.selectedProject } ?? library.projects.first
            ?? VoiceProject(name: "Personal")
    }
    var recipe: Recipe? { library.recipes.first { $0.id == library.selectedRecipe } ?? library.recipes.first }
    init(defaults: UserDefaults) {
        self.defaults = defaults
        library =
            defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(StudioLibrary.self, from: $0) }
            ?? StudioLibrary()
    }
    var plan: SessionPlan {
        SessionPlan(
            purpose: purpose, translate: library.translate, project: library.memory ? project.id : nil,
            recipe: purpose == .workflow ? recipe : nil)
    }
    func session(_ input: SessionPlan, for text: String) -> SessionPlan {
        guard input.purpose == .dictate, text.count < 2000 else { return input }
        let lower = text.lowercased().trimmed
        guard
            let recipe = library.recipes.first(where: { recipe in
                let trigger = "run workflow " + recipe.name.lowercased()
                return lower == trigger
                    || (lower.hasPrefix(trigger)
                        && lower.dropFirst(trigger.count).first.map { !$0.isLetter && !$0.isNumber } == true)
            })
        else { return input }
        var updated = input
        updated.purpose = .workflow
        updated.recipe = recipe
        return updated
    }

    func addProject(_ name: String) {
        guard !name.trimmed.isEmpty else { return }
        let item = VoiceProject(name: name.trimmed.prefixString(70))
        library.projects.append(item)
        library.selectedProject = item.id
        library.memory = true
    }
    func remember() {
        guard let i = library.projects.firstIndex(where: { $0.id == project.id }) else { return }
        library.projects[i].remember(
            newTopic.prefixString(100), detail: newDetail.prefixString(6000), source: newSource)
        newDetail = ""
        newTopic = ""
        newSource = nil
        library.memory = true
    }
    func forget(topic: String) {
        guard let i = library.projects.firstIndex(where: { $0.id == project.id }) else { return }
        library.projects[i].facts.removeAll { $0.topic.localizedCaseInsensitiveCompare(topic) == .orderedSame }
    }
    func saveRecipe(_ recipe: Recipe) {
        guard !recipe.name.trimmed.isEmpty, !recipe.instructions.trimmed.isEmpty else { return }
        if let i = library.recipes.firstIndex(where: { $0.id == recipe.id }) {
            library.recipes[i] = recipe
        } else {
            library.recipes.append(recipe)
        }
        library.selectedRecipe = recipe.id
    }
    func context(_ id: UUID?, for text: String) -> String {
        guard library.memory, let id else { return "" }
        return library.projects.first(where: { $0.id == id })?.context(for: text) ?? ""
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func prefixString(_ length: Int) -> String { String(prefix(length)) }
}

enum StudioError: LocalizedError {
    case invalidShare, needsLocalModel, incomplete, capture, pack, decode
    var errorDescription: String? {
        switch self {
        case .invalidShare: "Choose a valid FlowVoice workflow file under 32 KB."
        case .needsLocalModel: "Set up the local model in Settings → Assistant."
        case .incomplete: "The assistant returned an incomplete answer. The original is safe in History."
        case .capture: "Couldn’t capture this area. Allow Screen Recording for FlowVoice and try again."
        case .pack: "Open Settings → Languages to install and verify the speech pack."
        case .decode: "The speech pack couldn’t transcribe this section. The recording is available to retry."
        }
    }
}
