import Foundation

/// Processes raw transcription text to apply smart formatting:
/// - Voice commands for punctuation, line breaks, paragraphs
/// - Automatic list detection (numbered and bulleted)
/// - Correction commands ("scratch that", "actually")
/// Runs BEFORE Claude enhancement (or standalone if no API key).
final class TextFormatter {

    /// Apply all formatting rules to a raw transcript.
    func format(_ text: String) -> String {
        var result = text

        // 1. Handle corrections first ("scratch that", "no wait", etc.)
        result = applyCorrections(result)

        // 2. Replace voice commands for line/paragraph breaks
        result = applyBreakCommands(result)

        // 3. Replace spoken punctuation commands
        result = applyPunctuationCommands(result)

        // 4. Detect and format numbered lists
        result = formatNumberedLists(result)

        // 5. Detect and format bullet lists
        result = formatBulletLists(result)

        // 6. Clean up whitespace
        result = cleanWhitespace(result)

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Corrections

    private func applyCorrections(_ text: String) -> String {
        var result = text

        // "scratch that" / "delete that" - remove the previous sentence/phrase
        let scratchPatterns = [
            "scratch that",
            "delete that",
            "erase that",
            "remove that",
            "undo that",
            "never mind",
            "nevermind"
        ]

        for pattern in scratchPatterns {
            while let range = result.range(of: pattern, options: .caseInsensitive) {
                // Remove everything from the last sentence boundary to "scratch that"
                let before = result[result.startIndex..<range.lowerBound]
                    .trimmingCharacters(in: .whitespaces)

                // A recognizer can insert a full stop just before and after the command.
                // Skip trailing punctuation before looking for the preceding thought.
                let thought = before.trimmingCharacters(in: CharacterSet(charactersIn: ".!? ").union(.whitespacesAndNewlines))
                let keep = thought.lastIndex(where: { ".!?".contains($0) }).map { String(thought[...$0]) } ?? ""
                let after = result[range.upperBound...].drop(while: { ".,!?".contains($0) || $0.isWhitespace })
                result = keep.isEmpty ? String(after) : keep + " " + after
            }
        }

        // "actually [correction]" / "I mean [correction]" / "no wait [correction]"
        // These replace the previous phrase with what follows
        let correctionPatterns = [
            "no wait ",
            "actually I meant ",
            "I mean ",
            "let me rephrase ",
            "what I meant was ",
            "correction ",
        ]

        for pattern in correctionPatterns {
            while let range = result.range(of: pattern, options: .caseInsensitive) {
                let before = result[result.startIndex..<range.lowerBound]
                    .trimmingCharacters(in: .whitespaces)
                let after = result[range.upperBound...]

                // Remove from the last sentence/clause boundary
                if let lastBound = before.lastIndex(where: { ".!?,;".contains($0) }) {
                    let keepIndex = before.index(after: lastBound)
                    result = String(before[before.startIndex..<keepIndex]) + " " + String(after)
                } else {
                    result = String(after)
                }
            }
        }

        return result
    }

    // MARK: - Break Commands

    private func applyBreakCommands(_ text: String) -> String {
        var result = text

        // Paragraph break commands (must check before line break to avoid partial matches)
        let paragraphPatterns = [
            "new paragraph",
            "next paragraph",
            "start a new paragraph",
            "begin a new paragraph",
            "go to a new paragraph",
            "move to a new paragraph",
            "start new paragraph",
            "begin new paragraph",
            "double enter",
        ]
        result = replaceBreaks(paragraphPatterns, in: result, with: "\n\n")

        // Line break commands
        let linePatterns = [
            "new line",
            "next line",
            "line break",
            "skip a line",
            "line skip",
            "start a new line",
            "begin a new line",
            "go to a new line",
            "move to a new line",
            "start new line",
            "begin new line",
            "enter",
            "press enter",
        ]
        return replaceBreaks(linePatterns, in: result, with: "\n")
    }

    private func replaceBreaks(_ phrases: [String], in text: String, with separator: String) -> String {
        let alternatives = phrases.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return text.replacingOccurrences(of: "\\b(?:\(alternatives))\\b", with: separator,
                                        options: [.caseInsensitive, .regularExpression])
    }

    // MARK: - Punctuation Commands

    private func applyPunctuationCommands(_ text: String) -> String {
        // Order matters: longer patterns first to avoid partial matches
        let replacements: [(String, String)] = [
            // Multi-word first
            ("exclamation point", "!"),
            ("exclamation mark", "!"),
            ("question mark", "?"),
            ("quotation mark", "\""),
            ("open quote", "\""),
            ("close quote", "\""),
            ("open quotes", "\""),
            ("close quotes", "\""),
            ("open parenthesis", "("),
            ("close parenthesis", ")"),
            ("open paren", "("),
            ("close paren", ")"),
            ("open bracket", "["),
            ("close bracket", "]"),
            ("open brace", "{"),
            ("close brace", "}"),
            ("em dash", "—"),
            ("en dash", "–"),
            ("at sign", "@"),
            ("hash sign", "#"),
            ("hashtag", "#"),
            ("dollar sign", "$"),
            ("percent sign", "%"),
            ("ampersand", "&"),
            ("forward slash", "/"),
            ("back slash", "\\"),
            ("degrees celsius", "°C"),
            ("degrees fahrenheit", "°F"),
            ("degree symbol", "°"),
            ("three dots", "…"),
            ("dot dot dot", "…"),
            // Single word
            ("comma", ","),
            ("period", "."),
            ("colon", ":"),
            ("semicolon", ";"),
            ("ellipsis", "…"),
            ("dash", "—"),
            ("hyphen", "-"),
            ("slash", "/"),
            ("backslash", "\\"),
            ("underscore", "_"),
            ("trademark", "™"),
            ("copyright", "©"),
            ("percent", "%"),
            ("plus", "+"),
            ("minus", "-"),
            ("equals", "="),
            ("tilde", "~"),
            ("asterisk", "*"),
            ("ampersand", "&"),
        ]

        var result = text
        for (spoken, punctuation) in replacements {
            // Match the spoken word surrounded by word boundaries or whitespace
            // Replace and remove extra spaces around punctuation
            let pattern = "\\s*\\b\(NSRegularExpression.escapedPattern(for: spoken))\\b\\s*"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                // For opening punctuation, add space before and no space after
                // For closing punctuation and most marks, no space before
                let isOpening = "([{\"".contains(punctuation)
                let replacement = isOpening ? " \(punctuation)" : "\(punctuation) "
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: replacement
                )
            }
        }

        return result
    }

    // MARK: - List Detection

    private func formatNumberedLists(_ text: String) -> String {
        var result = text

        // Pattern: "number one ... number two ... number three ..."
        // or "one ... two ... three ..."
        // or "first ... second ... third ..."
        // or "1 ... 2 ... 3 ..."

        // Detect ordinal-based lists: "first X second Y third Z"
        let ordinals = [
            ("first", 1), ("second", 2), ("third", 3), ("fourth", 4),
            ("fifth", 5), ("sixth", 6), ("seventh", 7), ("eighth", 8),
            ("ninth", 9), ("tenth", 10)
        ]

        // Check if the text contains at least 2 consecutive ordinals
        var foundOrdinals: [(String, Int, Range<String.Index>)] = []
        for (word, num) in ordinals {
            let pattern = "\\b\(word)\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let nsRange = NSRange(result.startIndex..., in: result)
                regex.enumerateMatches(in: result, range: nsRange) { match, _, _ in
                    if let match, let range = Range(match.range, in: result) {
                        foundOrdinals.append((word, num, range))
                    }
                }
            }
        }

        // Sort by position in text
        foundOrdinals.sort { $0.2.lowerBound < $1.2.lowerBound }

        // Check for consecutive sequence (at least 2 items)
        if foundOrdinals.count >= 2 {
            var isSequential = true
            for i in 1..<foundOrdinals.count {
                if foundOrdinals[i].1 != foundOrdinals[i-1].1 + 1 {
                    isSequential = false
                    break
                }
            }

            if isSequential {
                // Build the list from the ordinal positions
                var items: [(Int, String)] = []
                for i in 0..<foundOrdinals.count {
                    let startAfterOrdinal = foundOrdinals[i].2.upperBound
                    let end: String.Index
                    if i + 1 < foundOrdinals.count {
                        end = foundOrdinals[i + 1].2.lowerBound
                    } else {
                        end = result.endIndex
                    }
                    let item = String(result[startAfterOrdinal..<end])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))
                        .trimmingCharacters(in: .whitespaces)
                    if !item.isEmpty {
                        items.append((foundOrdinals[i].1, item))
                    }
                }

                if items.count >= 2 {
                    // Find the text before the first ordinal
                    let prefix = String(result[result.startIndex..<foundOrdinals[0].2.lowerBound])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let suffix = ""

                    let listText = items.map { "\($0.0). \($0.1)" }.joined(separator: "\n")
                    result = (prefix.isEmpty ? "" : prefix + "\n") + listText + suffix
                }
            }
        }

        // Also detect "number one ... number two ..." pattern
        let numberWordPattern = "\\bnumber (one|two|three|four|five|six|seven|eight|nine|ten)\\b"
        if let regex = try? NSRegularExpression(pattern: numberWordPattern, options: .caseInsensitive) {
            let nsRange = NSRange(result.startIndex..., in: result)
            let matches = regex.matches(in: result, range: nsRange)
            if matches.count >= 2 {
                let wordToNum: [String: Int] = [
                    "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                    "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10
                ]
                var items: [(Int, String, Range<String.Index>)] = []
                for match in matches {
                    if let range = Range(match.range, in: result),
                       let wordRange = Range(match.range(at: 1), in: result) {
                        let word = String(result[wordRange]).lowercased()
                        if let num = wordToNum[word] {
                            items.append((num, "", range))
                        }
                    }
                }

                if items.count >= 2 {
                    // Extract text between each "number X" marker
                    var listItems: [(Int, String)] = []
                    for i in 0..<items.count {
                        let start = items[i].2.upperBound
                        let end = i + 1 < items.count ? items[i + 1].2.lowerBound : result.endIndex
                        let text = String(result[start..<end])
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))
                            .trimmingCharacters(in: .whitespaces)
                        if !text.isEmpty {
                            listItems.append((items[i].0, text))
                        }
                    }

                    if listItems.count >= 2 {
                        let prefix = String(result[result.startIndex..<items[0].2.lowerBound])
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        let listText = listItems.map { "\($0.0). \($0.1)" }.joined(separator: "\n")
                        result = (prefix.isEmpty ? "" : prefix + "\n") + listText
                    }
                }
            }
        }

        return result
    }

    private func formatBulletLists(_ text: String) -> String {
        // Detect bullet list voice commands
        // "bullet [item]" or "bullet point [item]"
        let bulletPattern = "\\bbullet\\s*(?:point)?\\s+"
        guard let regex = try? NSRegularExpression(pattern: bulletPattern, options: .caseInsensitive) else {
            return text
        }

        let nsRange = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: nsRange)

        guard matches.count >= 2 else { return text }

        var result = text
        // Process in reverse order to preserve ranges
        for match in matches.reversed() {
            if let range = Range(match.range, in: result) {
                result.replaceSubrange(range, with: "\n• ")
            }
        }

        // Clean up leading newline if the text starts with a bullet
        if result.hasPrefix("\n• ") {
            result = String(result.dropFirst())
        }

        return result
    }

    // MARK: - Whitespace Cleanup

    private func cleanWhitespace(_ text: String) -> String {
        var result = text

        // Remove spaces before punctuation
        let spaceBefore = "\\s+([.,;:!?\\)\\]\\}])"
        if let regex = try? NSRegularExpression(pattern: spaceBefore) {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "$1"
            )
        }

        // Ensure space after punctuation (except before newlines)
        let spaceAfter = "([.,;:!?])(?=[A-Za-z])"
        if let regex = try? NSRegularExpression(pattern: spaceAfter) {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "$1 "
            )
        }

        // Collapse multiple spaces into one (but preserve newlines)
        let multiSpace = "[ \\t]+"
        if let regex = try? NSRegularExpression(pattern: multiSpace) {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: " "
            )
        }

        // Collapse more than 2 consecutive newlines into 2
        let multiNewline = "\\n{3,}"
        if let regex = try? NSRegularExpression(pattern: multiNewline) {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "\n\n"
            )
        }

        // Clean spaces around newlines
        let spaceNewline = "[ \\t]*\\n[ \\t]*"
        if let regex = try? NSRegularExpression(pattern: spaceNewline) {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "\n"
            )
        }

        return result
    }
}
