import Foundation

struct ClaudeMessage: Codable {
    let role: String
    let content: String
}

struct ClaudeRequest: Codable {
    let model: String
    let max_tokens: Int
    let system: String
    let messages: [ClaudeMessage]
}

struct ClaudeResponse: Codable {
    struct Content: Codable {
        let type: String
        let text: String
    }

    let id: String
    let content: [Content]
}

struct ClaudeAPIError: Codable {
    struct ErrorDetail: Codable {
        let type: String
        let message: String
    }
    let error: ErrorDetail
}

final class ClaudeAPIClient {
    private let session = URLSession.shared
    private let baseURL = URL(string: "https://api.anthropic.com/v1/messages")!
    private let apiVersion = "2023-06-01"
    private let model = "claude-haiku-4-5-20251001"

    var apiKey: String

    init(apiKey: String = "") {
        self.apiKey = apiKey
    }

    func sendMessage(system: String, userMessage: String, maxTokens: Int = 2048) async throws -> String {
        guard !apiKey.isEmpty else {
            throw ClaudeClientError.missingAPIKey
        }

        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = 15

        let body = ClaudeRequest(
            model: model,
            max_tokens: maxTokens,
            system: system,
            messages: [
                ClaudeMessage(role: "user", content: userMessage)
            ]
        )

        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ClaudeClientError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            if let errorResponse = try? JSONDecoder().decode(ClaudeAPIError.self, from: data) {
                throw ClaudeClientError.apiError(
                    status: httpResponse.statusCode,
                    message: errorResponse.error.message
                )
            }
            throw ClaudeClientError.httpError(statusCode: httpResponse.statusCode)
        }

        let claudeResponse = try JSONDecoder().decode(ClaudeResponse.self, from: data)

        guard let text = claudeResponse.content.first?.text else {
            throw ClaudeClientError.emptyResponse
        }

        return text
    }
}

enum ClaudeClientError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case httpError(statusCode: Int)
    case apiError(status: Int, message: String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Claude API key is not set. Please add it in Settings."
        case .invalidResponse:
            return "Received an invalid response from the Claude API."
        case .httpError(let code):
            return "HTTP error \(code) from Claude API."
        case .apiError(_, let message):
            return "Claude API error: \(message)"
        case .emptyResponse:
            return "Claude returned an empty response."
        }
    }
}
