import Foundation

struct MeetingNotes {
    enum Category: String, CaseIterable, Codable {
        case decision = "Decisions"
        case commitment = "Commitments"
        case question = "Open questions"
        case scope = "Extra work"
        case review = "Check agreement"
        var icon: String {
            switch self {
            case .decision: "checkmark.seal"
            case .commitment: "list.bullet.clipboard"
            case .question: "questionmark.bubble"
            case .scope: "plus.circle"
            case .review: "exclamationmark.triangle"
            }
        }
    }
    struct Item: Identifiable, Equatable {
        let kind: Category
        let quote: String
        let sample: Int
        var prior: String?
        var id: String { "\(kind.rawValue)/\(sample)/\(quote)" }
        var timestamp: String { Flow.duration(Double(sample) / Double(SpeechWindow.rate)) }
    }
    var items = [Item]()
    var dismissed = Set<String>()
    var visible: [Item] { items.filter { !dismissed.contains($0.id) } }
    var next = 0
    var goal = ""
    var goalMentioned = false
    var report: String {
        Category.allCases.compactMap { kind in
            let matches = visible.filter { $0.kind == kind }
            guard !matches.isEmpty else { return nil }
            return kind.rawValue + "\n"
                + matches.map { line in
                    "• " + line.timestamp + "  " + line.quote
                        + (line.prior.map { "\n  Previously agreed • " + $0 } ?? "")
                }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    // Suggestions appear without a language model or a network request. They never change project memory.
    mutating func update(_ draft: TranscriptDraft, facts: [ProjectFact]) {
        while next < draft.parts.count {
            let i = next
            next += 1
            guard let phrase = draft.parts[i].text, !phrase.isEmpty else { continue }
            let start = i == 0 ? 0 : draft.parts[i - 1].end
            var section = ""
            for character in phrase {
                section.append(character)
                if "?!.\n".contains(character) {
                    consider(section.trimmed, sample: start, facts: facts)
                    section = ""
                }
            }
            consider(section.trimmed, sample: start, facts: facts)
        }
    }
    mutating func consider(_ quote: String, sample: Int, facts: [ProjectFact]) {
        guard !quote.isEmpty else { return }
        let line = " " + quote.lowercased().replacingOccurrences(of: "’", with: "'") + " "
        if !goal.trimmed.isEmpty && line.localizedStandardContains(goal.trimmed) { goalMentioned = true }
        func contains(_ choices: [String]) -> Bool { choices.contains { line.contains(" " + $0) } }
        var kinds = [Category]()
        if contains([
            "we decided", "we agree", "agreed", "decision is", "let's go with", "go ahead with", "we chose",
            "ons het besluit", "tumeamua", "sinqume", "sivumelene",
        ]) {
            kinds.append(.decision)
        }
        if contains([
            "i'll ", "i will ", "we'll ", "we will ", "by friday", "i promise", "action item", "ek sal ", "ons sal ",
            "nitafanya", "nitatuma", "ngizo", "ngiza ku",
        ]) {
            kinds.append(.commitment)
        }
        if quote.contains("?")
            || [
                "who ", "what ", "where ", "when ", "why ", "how ", "can we ", "can you ", "hoe ", "wanneer ", "nini ",
                "lini ", "nani ",
            ].contains(where: line.trimmed.hasPrefix)
        {
            kinds.append(.question)
        }
        if contains([
            "also add", "additional ", "extra ", "out of scope", "outside the scope", "as well as", "on top of",
            "add another", "bykomende ", "ook byvoeg",
        ]) {
            kinds.append(.scope)
        }
        for kind in kinds { items.append(Item(kind: kind, quote: quote, sample: sample)) }
        for fact in facts where line.localizedStandardContains(fact.topic) {
            if !line.localizedStandardContains(fact.detail)
                && (contains(["instead", "change", "increase", "reduce", "no longer", "move", "now ", "new "])
                    || line.contains(where: \.isNumber))
            {
                items.append(Item(kind: .review, quote: quote, sample: sample, prior: fact.detail))
            }
        }
    }
}

struct DraftRequest {
    let plan: SessionPlan
    let text: String
    let context: String
    let evidence: String
    var instructions: String {
        switch plan.purpose {
        case .builder, .point:
            "Turn this spoken request into an implementation brief. Use sections Objective, Requirements, Preserve, Decisions, Questions, Acceptance checks. Respect corrections and flag unresolved conflicts. Ask only necessary questions. Reference numbered screen marks where relevant. Never claim the work is done."
        case .workflow: plan.recipe?.instructions ?? "Organize the note."
        case .meeting:
            "Prepare meeting notes, decisions, action items with owners and dates, unanswered questions, extra work or changes to earlier agreements, a short follow-up email and a proposal outline if requested. Quote evidence. Mark missing details as unknown."
        case .dictate: "Draft a clear reply using only the source and the current project decisions."
        }
    }
    var input: String {
        [
            context.isEmpty ? nil : "Current project notes\n" + context,
            evidence.isEmpty ? nil : "Review notes\n" + evidence, "Spoken request\n" + text,
        ].compactMap { $0 }.joined(separator: "\n\n")
    }
    var outline: String {
        // A useful, editable handoff even on a Mac with no local writing model.
        var notes = MeetingNotes()
        for sentence in text.split(whereSeparator: { ".\n".contains($0) }) {
            notes.consider(String(sentence).trimmed, sample: 0, facts: [])
        }
        if plan.purpose == .meeting {
            return [evidence.isEmpty ? notes.report : evidence, "Transcript\n" + text].filter { !$0.isEmpty }.joined(
                separator: "\n\n")
        }
        if plan.purpose == .workflow { return instructions + "\n\n" + input }
        let pieces = text.split(whereSeparator: { ".\n".contains($0) }).map { String($0).trimmed }.filter {
            !$0.isEmpty
        }
        let preserve = pieces.filter { line in
            ["keep ", "preserve ", "don't ", "do not ", "must not ", "still ", "without "].contains {
                line.localizedStandardContains($0)
            }
        }
        let check = pieces.filter { line in
            ["check ", "verify ", "test ", "should ", "must "].contains { line.localizedStandardContains($0) }
        }
        let groups = [
            ("Objective", Array(pieces.prefix(1))), ("Requirements", Array(pieces.dropFirst())), ("Preserve", preserve),
            ("Decisions", notes.visible.filter { $0.kind == .decision }.map(\.quote)),
            ("Questions", notes.visible.filter { $0.kind == .question }.map(\.quote)), ("Acceptance checks", check),
            ("Current project notes", [context]), ("Screen marks", [evidence]),
        ]
        return groups.compactMap { header, lines in
            let visible = lines.filter { !$0.isEmpty }
            return visible.isEmpty ? nil : header + "\n" + visible.map { "• " + $0 }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
