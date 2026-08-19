import XCTest
@testable import CharlesCore

final class ReportGeneratorTests: XCTestCase {
    final class StubClient: ChatCompletionClient {
        var received: [ChatMessage] = []
        var response: String
        init(response: String) { self.response = response }
        func complete(messages: [ChatMessage]) async throws -> String {
            received = messages
            return response
        }
    }

    func testEveningReportSendsSummaryAndReturnsContent() async throws {
        let stub = StubClient(response: "# Today\nYou coded.")
        let gen = ReportGenerator(client: stub)
        let out = try await gen.eveningReport(activitySummary: "- Xcode: 90 min")
        XCTAssertEqual(out, "# Today\nYou coded.")
        XCTAssertTrue(stub.received.contains { $0.content.contains("- Xcode: 90 min") })
    }

    func testMorningReportIncludesTodos() async throws {
        let stub = StubClient(response: "Do X first.")
        let gen = ReportGenerator(client: stub)
        let todos = [Todo(title: "Finish plan"), Todo(title: "Email Bob")]
        let out = try await gen.morningReport(recentSummary: "- Xcode: 3h over 2 days", todos: todos)
        XCTAssertEqual(out, "Do X first.")
        let joined = stub.received.map { $0.content }.joined(separator: "\n")
        XCTAssertTrue(joined.contains("Finish plan"))
        XCTAssertTrue(joined.contains("Email Bob"))
    }
}
