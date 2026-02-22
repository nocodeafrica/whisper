import Foundation

struct DictationContext {
    let appName: String
    let appBundleID: String
    let appCategory: AppCategory
    let personalDictionary: [String: String]
}

final class TextEnhancer {
    private let client: ClaudeAPIClient

    init(client: ClaudeAPIClient) {
        self.client = client
    }

    func enhance(rawTranscript: String, context: DictationContext) async throws -> String {
        guard !rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ""
        }

        var dictEntries = ""
        if !context.personalDictionary.isEmpty {
            let entries = context.personalDictionary
                .map { "\"\($0.key)\" → \"\($0.value)\"" }
                .joined(separator: "\n")
            dictEntries = "\n\nPersonal dictionary (apply these corrections):\n\(entries)"
        }

        let system = """
        You are a dictation text enhancer. Your ONLY job is to clean up voice-transcribed text and return the polished result. Return ONLY the cleaned text — no explanations, no quotes, no prefixes.

        Rules:
        1. Remove filler words: um, uh, like (when used as filler), you know, I mean, sort of, kind of, basically, actually (when filler), right?, so (at start of sentence when filler)
        2. Handle course corrections: if the speaker says "no wait", "actually I meant", "scratch that", "let me rephrase", keep only the final intended version
        3. Add proper punctuation and capitalization
        4. Fix obvious grammar issues from speech-to-text errors
        5. Do NOT change the meaning, tone, or add/remove information
        6. Do NOT add greetings, sign-offs, or any text the speaker didn't say
        7. Preserve technical terms, proper nouns, and jargon exactly

        Context: The user is typing in \(context.appName) (\(context.appCategory.rawValue)).
        \(context.appCategory.formattingGuidance)\(dictEntries)
        """

        let result = try await client.sendMessage(
            system: system,
            userMessage: rawTranscript,
            maxTokens: max(500, rawTranscript.count * 2)
        )

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func executeCommand(
        command: String,
        selectedText: String,
        context: DictationContext
    ) async throws -> String {
        let system = """
        You are a voice command executor. The user has selected some text and given a voice command to transform it. Execute the command and return ONLY the transformed text — no explanations, no quotes, no prefixes.

        The user is working in \(context.appName) (\(context.appCategory.rawValue)).

        Common commands and what they mean:
        - "make this friendlier/professional/casual" → adjust tone
        - "fix this" / "fix grammar" → correct grammar and spelling
        - "make this shorter" / "summarize" → condense the text
        - "make this longer" / "expand" → elaborate on the text
        - "bullet points" / "make a list" → convert to bullet points
        - "rewrite" → rewrite while preserving meaning
        - "translate to [language]" → translate the text

        Return ONLY the result text.
        """

        let userMessage = """
        Selected text:
        \(selectedText)

        Command: \(command)
        """

        let result = try await client.sendMessage(
            system: system,
            userMessage: userMessage,
            maxTokens: max(500, selectedText.count * 3)
        )

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
