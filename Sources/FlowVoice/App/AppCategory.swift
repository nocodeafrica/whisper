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
            return "Format professionally with proper paragraphs. Use a clear, professional tone."
        case .chat:
            return "Keep it conversational and casual. Short sentences, no overly formal language."
        case .code:
            return "Preserve any technical terms, variable names, and code-related jargon exactly. Use concise language appropriate for code comments or commit messages."
        case .document:
            return "Use proper document formatting with complete sentences and paragraphs."
        case .browser:
            return "Format appropriately based on context — could be a search query, form field, or text input."
        case .terminal:
            return "Keep it concise and technical. Preserve command names and flags exactly."
        case .notes:
            return "Use a natural, slightly informal tone. Bullet points are fine."
        case .other:
            return "Use clear, well-formatted text with proper punctuation."
        }
    }
}
