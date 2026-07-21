import Foundation

/// Categories of applications for context-aware text formatting.
enum AppCategory: String {
    case email
    case chat
    case code
    case document
    case browser
    case terminal
    case notes
    case other

    var formattingGuidance: String {
        switch self {
        case .email:
            return """
            Format professionally with proper paragraphs. Use a clear, professional tone. \
            When the user lists items, format them as a numbered or bulleted list. \
            Separate greeting, body, and sign-off with paragraph breaks.
            """
        case .chat:
            return """
            Keep it conversational and casual. Short sentences, no overly formal language. \
            Generally keep as a single block of text unless the user is clearly listing things. \
            Don't add paragraph breaks for short messages.
            """
        case .code:
            return """
            Preserve any technical terms, variable names, and code-related jargon exactly. \
            Use concise language appropriate for code comments or commit messages. \
            If listing changes or items, use a bulleted or numbered list.
            """
        case .document:
            return """
            Use proper document formatting with complete sentences and paragraphs. \
            When the user lists items, use numbered or bulleted lists. \
            Separate distinct ideas into paragraphs.
            """
        case .browser:
            return """
            Format appropriately based on context — could be a search query, form field, or text input. \
            For short inputs like search queries, keep as single line. \
            For longer text areas, apply full formatting with lists and paragraphs.
            """
        case .terminal:
            return "Keep it concise and technical. Preserve command names and flags exactly."
        case .notes:
            return """
            Use a natural, slightly informal tone. \
            Bullet points and numbered lists are great for notes. \
            Use paragraph breaks between distinct ideas or topics.
            """
        case .other:
            return """
            Use clear, well-formatted text with proper punctuation. \
            Format lists when the user is enumerating items. \
            Use paragraph breaks between distinct topics.
            """
        }
    }
}
