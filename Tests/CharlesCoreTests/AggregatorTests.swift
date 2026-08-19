import XCTest
@testable import CharlesCore

final class AggregatorTests: XCTestCase {
    func testSummaryGroupsByAppByTime() {
        let base = Date(timeIntervalSince1970: 0)
        let intervals = [
            ActivityInterval(startTs: base, endTs: base.addingTimeInterval(600),
                             bundleId: "x", appName: "Xcode", windowTitle: "Store.swift"),
            ActivityInterval(startTs: base.addingTimeInterval(600), endTs: base.addingTimeInterval(900),
                             bundleId: "c", appName: "Chrome", tabTitle: "GRDB docs", tabUrl: "https://swiftpackageindex.com"),
            ActivityInterval(startTs: base.addingTimeInterval(900), endTs: base.addingTimeInterval(1200),
                             bundleId: "i", appName: "Idle", isIdle: true)
        ]
        let s = Aggregator.summarize(intervals)
        XCTAssertTrue(s.contains("Xcode"))
        XCTAssertTrue(s.contains("10 min"))
        XCTAssertTrue(s.contains("Chrome"))
        XCTAssertFalse(s.contains("Idle"))
        // Xcode (10 min) listed before Chrome (5 min)
        XCTAssertLessThan(s.range(of: "Xcode")!.lowerBound, s.range(of: "Chrome")!.lowerBound)
    }

    func testEmpty() {
        XCTAssertEqual(Aggregator.summarize([]), "No activity recorded.")
    }
}
