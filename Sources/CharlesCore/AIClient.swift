import Foundation

public protocol ChatCompletionClient {
    func complete(messages: [ChatMessage]) async throws -> String
}

public enum AIError: Error, Equatable {
    case http(Int)
    case malformedResponse
}

public final class OpenAICompatibleClient: ChatCompletionClient {
    private let settings: AISettings
    private let session: URLSession

    public init(settings: AISettings, session: URLSession = .shared) {
        self.settings = settings
        self.session = session
    }

    public func complete(messages: [ChatMessage]) async throws -> String {
        let base = settings.baseURL.hasSuffix("/") ? String(settings.baseURL.dropLast()) : settings.baseURL
        guard let url = URL(string: base + "/v1/chat/completions") else { throw AIError.malformedResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: "Authorization")
        struct Body: Encodable { let model: String; let messages: [ChatMessage] }
        req.httpBody = try JSONEncoder().encode(Body(model: settings.model, messages: messages))

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw AIError.http(http.statusCode)
        }
        struct Resp: Decodable {
            struct Choice: Decodable { struct Msg: Decodable { let content: String }; let message: Msg }
            let choices: [Choice]
        }
        guard let parsed = try? JSONDecoder().decode(Resp.self, from: data),
              let content = parsed.choices.first?.message.content else {
            throw AIError.malformedResponse
        }
        return content
    }
}

public struct ReportGenerator {
    private let client: ChatCompletionClient
    public init(client: ChatCompletionClient) { self.client = client }

    public func eveningReport(activitySummary: String) async throws -> String {
        let system = ChatMessage(role: "system", content:
            "You are a concise productivity assistant. Given a summary of the user's computer activity today, write a short Markdown review of what they accomplished. Group by theme, be specific, no fluff.")
        let user = ChatMessage(role: "user", content:
            "Here is today's activity summary:\n\n\(activitySummary)\n\nWrite the evening review.")
        return try await client.complete(messages: [system, user])
    }

    public func morningReport(recentSummary: String, todos: [Todo]) async throws -> String {
        let todoText = todos.isEmpty ? "(none)" : todos.map { "- \($0.title)" }.joined(separator: "\n")
        let system = ChatMessage(role: "system", content:
            "You are a concise planning assistant. Given the user's recent activity and their current todos, propose what they should focus on today with suggested priority. Short Markdown, actionable.")
        let user = ChatMessage(role: "user", content:
            "Recent activity (last few days):\n\(recentSummary)\n\nCurrent todos:\n\(todoText)\n\nWrite the morning plan.")
        return try await client.complete(messages: [system, user])
    }

    public func weeklyReport(activitySummary: String, dailyReports: String) async throws -> String {
        let system = ChatMessage(role: "system", content:
            "You are a concise productivity assistant. Given a week of computer-activity summary and the user's daily reviews, write a weekly summary in Markdown: main themes and accomplishments, time distribution, notable progress, and 2-3 suggestions for next week. Group by theme, be specific, no fluff.")
        let user = ChatMessage(role: "user", content:
            "This week's aggregated activity:\n\(activitySummary)\n\nThis week's daily reviews:\n\(dailyReports)\n\nWrite the weekly summary.")
        return try await client.complete(messages: [system, user])
    }
}
