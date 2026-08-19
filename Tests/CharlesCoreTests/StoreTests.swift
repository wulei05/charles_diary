import XCTest
@testable import CharlesCore

final class StoreTests: XCTestCase {
    func testSaveAndFetchIntervalByDay() throws {
        let store = try Store.inMemory()
        let base = Date(timeIntervalSince1970: 1_700_000_000) // fixed
        var a = ActivityInterval(startTs: base, endTs: base.addingTimeInterval(60),
                                 bundleId: "com.apple.dt.Xcode", appName: "Xcode")
        try store.saveInterval(&a)
        XCTAssertNotNil(a.id)
        let day = Store.dayString(base)
        let fetched = try store.intervals(on: day)
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.appName, "Xcode")
    }

    func testFetchByRangeOrdersByStart() throws {
        let store = try Store.inMemory()
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var later = ActivityInterval(startTs: base.addingTimeInterval(120), endTs: base.addingTimeInterval(180),
                                     bundleId: "b", appName: "B")
        var earlier = ActivityInterval(startTs: base, endTs: base.addingTimeInterval(60),
                                       bundleId: "a", appName: "A")
        try store.saveInterval(&later)
        try store.saveInterval(&earlier)
        let all = try store.intervals(from: base.addingTimeInterval(-10), to: base.addingTimeInterval(200))
        XCTAssertEqual(all.map { $0.appName }, ["A", "B"])
    }
}
