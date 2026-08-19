import XCTest
@testable import CharlesCore

final class IntervalBuilderTests: XCTestCase {
    private func sample(_ t: TimeInterval, app: String, title: String? = nil, idle: TimeInterval = 0) -> Sample {
        Sample(ts: Date(timeIntervalSince1970: t), bundleId: app, appName: app, windowTitle: title, idleSeconds: idle)
    }

    func testConsecutiveSameActivityMerges() {
        let b = IntervalBuilder()
        XCTAssertNil(b.add(sample(0, app: "Xcode", title: "A")))
        XCTAssertNil(b.add(sample(5, app: "Xcode", title: "A")))
        let done = b.flush()
        XCTAssertEqual(done?.appName, "Xcode")
        XCTAssertEqual(done?.startTs, Date(timeIntervalSince1970: 0))
        XCTAssertEqual(done?.endTs, Date(timeIntervalSince1970: 5))
    }

    func testActivityChangeFinalizesPrevious() {
        let b = IntervalBuilder()
        _ = b.add(sample(0, app: "Xcode", title: "A"))
        let finalized = b.add(sample(5, app: "Chrome", title: "B"))
        XCTAssertEqual(finalized?.appName, "Xcode")
        XCTAssertEqual(finalized?.endTs, Date(timeIntervalSince1970: 5))
    }

    func testIdleCollapses() {
        let b = IntervalBuilder(idleThreshold: 180)
        _ = b.add(sample(0, app: "Xcode", title: "A"))
        let finalized = b.add(sample(200, app: "Xcode", title: "A", idle: 200))
        XCTAssertEqual(finalized?.isIdle, false) // previous active interval closed
        let idleInterval = b.flush()
        XCTAssertEqual(idleInterval?.isIdle, true)
    }
}
