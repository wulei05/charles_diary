import XCTest
@testable import CharlesCore

final class ModelsTests: XCTestCase {
    func testDurationSeconds() {
        let start = Date(timeIntervalSince1970: 1000)
        let end = Date(timeIntervalSince1970: 1090)
        let i = ActivityInterval(startTs: start, endTs: end, bundleId: "com.apple.dt.Xcode", appName: "Xcode")
        XCTAssertEqual(i.durationSeconds, 90)
    }

    func testDeepseekDefault() {
        XCTAssertEqual(AISettings.deepseekDefault.model, "deepseek-chat")
        XCTAssertTrue(AISettings.deepseekDefault.apiKey.isEmpty)
    }
}
