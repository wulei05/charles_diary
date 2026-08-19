# Mac Activity Review Assistant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS menu-bar app that samples the active app / window title / Chrome tab into a local SQLite DB, and generates AI-written evening ("what did I do") and morning ("what should I do") reports pushed via system notifications.

**Architecture:** A Swift Package with two targets — a fully unit-tested `CharlesCore` library (models, SQLite store, interval merging, aggregation, AI report generation) and a `CharlesDiary` AppKit/SwiftUI executable (menu-bar UI, live sampler, permissions, scheduler). The executable is assembled into a proper `.app` bundle by a build script so macOS permissions and notifications work.

**Tech Stack:** Swift 5.9+, SwiftUI `MenuBarExtra`, GRDB.swift (SQLite), `URLSession` (OpenAI-compatible AI), Accessibility API + AppleScript for sampling, `UserNotifications`.

**Spec:** `docs/superpowers/specs/2026-08-19-mac-activity-review-assistant-design.md`

## Global Constraints

- Platform: macOS 13.0+ (`MenuBarExtra` requires 13). Swift tools 5.9+.
- All data stored locally only. No network except the user-configured AI endpoint.
- API keys stored in Keychain, never in the DB or `UserDefaults`.
- GRDB column names use camelCase matching Swift property names (avoids CodingKeys boilerplate).
- Default values are fixed: sample interval 5s, idle threshold 180s, evening report 21:00, morning report 08:00, default AI = DeepSeek (`https://api.deepseek.com`, model `deepseek-chat`).
- Core logic (`CharlesCore`) must be unit-testable with no AppKit/UI/network dependency; AI and sampling reach the outside world only through injected protocols.

---

## File Structure

```
Package.swift                              # two targets + GRDB dependency
Sources/
  CharlesCore/
    Models.swift                           # ActivityInterval, Todo, Report, ReportKind, Sample, AISettings, ChatMessage
    Store.swift                            # GRDB DatabaseQueue, migrations, CRUD
    IntervalBuilder.swift                  # merge live samples into intervals + idle handling
    Aggregator.swift                       # intervals -> compact text summary for AI
    AIClient.swift                         # ChatCompletionClient protocol + OpenAICompatibleClient + ReportGenerator
  CharlesDiary/
    main.swift                             # @main App entry, MenuBarExtra
    AppState.swift                         # ObservableObject wiring Store + services
    Sampler.swift                          # live NSWorkspace/AX/AppleScript sampling
    PermissionsManager.swift               # accessibility/automation/notification checks
    Scheduler.swift                        # fires morning/evening report generation + notifications
    Views/
      TodayView.swift
      ReportsView.swift
      TodosView.swift
      SettingsView.swift
Tests/
  CharlesCoreTests/
    ModelsTests.swift
    StoreTests.swift
    IntervalBuilderTests.swift
    AggregatorTests.swift
    ReportGeneratorTests.swift
Build/
  Info.plist                               # LSUIElement, AppleEvents usage desc, bundle id
  bundle.sh                                # assemble + ad-hoc sign CharlesDiary.app
```

---

### Task 1: Package scaffolding + core models

**Files:**
- Create: `Package.swift`
- Create: `Sources/CharlesCore/Models.swift`
- Create: `Sources/CharlesDiary/main.swift` (temporary stub so the executable target compiles)
- Test: `Tests/CharlesCoreTests/ModelsTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `struct ActivityInterval: Codable, FetchableRecord, MutablePersistableRecord, Identifiable { var id: Int64?; var startTs: Date; var endTs: Date; var bundleId: String; var appName: String; var windowTitle: String?; var tabTitle: String?; var tabUrl: String?; var isIdle: Bool }` with `var durationSeconds: TimeInterval { endTs.timeIntervalSince(startTs) }`
  - `struct Todo: Codable, FetchableRecord, MutablePersistableRecord, Identifiable { var id: Int64?; var title: String; var createdTs: Date; var done: Bool; var doneTs: Date? }`
  - `enum ReportKind: String, Codable { case morning, evening }`
  - `struct Report: Codable, FetchableRecord, MutablePersistableRecord, Identifiable { var id: Int64?; var kind: ReportKind; var day: String; var contentMarkdown: String; var createdTs: Date }`
  - `struct Sample { var ts: Date; var bundleId: String; var appName: String; var windowTitle: String?; var tabTitle: String?; var tabUrl: String?; var idleSeconds: TimeInterval }`
  - `struct AISettings: Codable, Equatable { var baseURL: String; var apiKey: String; var model: String; static let deepseekDefault = AISettings(baseURL: "https://api.deepseek.com", apiKey: "", model: "deepseek-chat") }`
  - `struct ChatMessage: Codable, Equatable { var role: String; var content: String }`

- [ ] **Step 1: Write `Package.swift`**

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CharlesDiary",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.0.0")
    ],
    targets: [
        .target(
            name: "CharlesCore",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .executableTarget(
            name: "CharlesDiary",
            dependencies: ["CharlesCore"]
        ),
        .testTarget(
            name: "CharlesCoreTests",
            dependencies: ["CharlesCore"]
        )
    ]
)
```

- [ ] **Step 2: Write `Sources/CharlesCore/Models.swift`** with the exact types listed in Interfaces above.

```swift
import Foundation
import GRDB

public struct ActivityInterval: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Equatable {
    public var id: Int64?
    public var startTs: Date
    public var endTs: Date
    public var bundleId: String
    public var appName: String
    public var windowTitle: String?
    public var tabTitle: String?
    public var tabUrl: String?
    public var isIdle: Bool
    public static let databaseTableName = "activity_intervals"
    public var durationSeconds: TimeInterval { endTs.timeIntervalSince(startTs) }
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
    public init(id: Int64? = nil, startTs: Date, endTs: Date, bundleId: String, appName: String,
                windowTitle: String? = nil, tabTitle: String? = nil, tabUrl: String? = nil, isIdle: Bool = false) {
        self.id = id; self.startTs = startTs; self.endTs = endTs; self.bundleId = bundleId
        self.appName = appName; self.windowTitle = windowTitle; self.tabTitle = tabTitle
        self.tabUrl = tabUrl; self.isIdle = isIdle
    }
}

public struct Todo: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Equatable {
    public var id: Int64?
    public var title: String
    public var createdTs: Date
    public var done: Bool
    public var doneTs: Date?
    public static let databaseTableName = "todos"
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
    public init(id: Int64? = nil, title: String, createdTs: Date = Date(), done: Bool = false, doneTs: Date? = nil) {
        self.id = id; self.title = title; self.createdTs = createdTs; self.done = done; self.doneTs = doneTs
    }
}

public enum ReportKind: String, Codable { case morning, evening }

public struct Report: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Equatable {
    public var id: Int64?
    public var kind: ReportKind
    public var day: String
    public var contentMarkdown: String
    public var createdTs: Date
    public static let databaseTableName = "reports"
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
    public init(id: Int64? = nil, kind: ReportKind, day: String, contentMarkdown: String, createdTs: Date = Date()) {
        self.id = id; self.kind = kind; self.day = day; self.contentMarkdown = contentMarkdown; self.createdTs = createdTs
    }
}

public struct Sample: Equatable {
    public var ts: Date
    public var bundleId: String
    public var appName: String
    public var windowTitle: String?
    public var tabTitle: String?
    public var tabUrl: String?
    public var idleSeconds: TimeInterval
    public init(ts: Date, bundleId: String, appName: String, windowTitle: String? = nil,
                tabTitle: String? = nil, tabUrl: String? = nil, idleSeconds: TimeInterval = 0) {
        self.ts = ts; self.bundleId = bundleId; self.appName = appName; self.windowTitle = windowTitle
        self.tabTitle = tabTitle; self.tabUrl = tabUrl; self.idleSeconds = idleSeconds
    }
}

public struct AISettings: Codable, Equatable {
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public init(baseURL: String, apiKey: String, model: String) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.model = model
    }
    public static let deepseekDefault = AISettings(baseURL: "https://api.deepseek.com", apiKey: "", model: "deepseek-chat")
}

public struct ChatMessage: Codable, Equatable {
    public var role: String
    public var content: String
    public init(role: String, content: String) { self.role = role; self.content = content }
}
```

- [ ] **Step 3: Write `Sources/CharlesDiary/main.swift` stub**

```swift
import Foundation
print("CharlesDiary placeholder")
```

- [ ] **Step 4: Write the failing test `Tests/CharlesCoreTests/ModelsTests.swift`**

```swift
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
```

- [ ] **Step 5: Run tests to verify they pass (resolves GRDB on first build)**

Run: `swift test --filter ModelsTests`
Expected: PASS (GRDB downloaded, package compiles).

- [ ] **Step 6: Commit**

```bash
git add Package.swift Sources Tests
git commit -m "feat: scaffold package and core models"
```

---

### Task 2: Store — database open, migrations, activity CRUD

**Files:**
- Create: `Sources/CharlesCore/Store.swift`
- Test: `Tests/CharlesCoreTests/StoreTests.swift`

**Interfaces:**
- Consumes: `ActivityInterval` from Task 1.
- Produces:
  - `final class Store` with:
    - `static func inMemory() throws -> Store`
    - `static func open(path: String) throws -> Store`
    - `func saveInterval(_ interval: inout ActivityInterval) throws`
    - `func intervals(on day: String) throws -> [ActivityInterval]` where `day` is `"yyyy-MM-dd"` in the local calendar; returns intervals whose `startTs` falls on that day, ordered by `startTs`.
    - `func intervals(from: Date, to: Date) throws -> [ActivityInterval]` ordered by `startTs`.
    - `static func dayString(_ date: Date, calendar: Calendar = .current) -> String`

- [ ] **Step 1: Write the failing test `Tests/CharlesCoreTests/StoreTests.swift`**

```swift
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter StoreTests`
Expected: FAIL ("cannot find 'Store' in scope").

- [ ] **Step 3: Write `Sources/CharlesCore/Store.swift`**

```swift
import Foundation
import GRDB

public final class Store {
    let dbQueue: DatabaseQueue

    init(dbQueue: DatabaseQueue) throws {
        self.dbQueue = dbQueue
        try Store.migrator.migrate(dbQueue)
    }

    public static func inMemory() throws -> Store {
        try Store(dbQueue: DatabaseQueue())
    }

    public static func open(path: String) throws -> Store {
        try Store(dbQueue: DatabaseQueue(path: path))
    }

    static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1") { db in
            try db.create(table: "activity_intervals") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("startTs", .datetime).notNull()
                t.column("endTs", .datetime).notNull()
                t.column("bundleId", .text).notNull()
                t.column("appName", .text).notNull()
                t.column("windowTitle", .text)
                t.column("tabTitle", .text)
                t.column("tabUrl", .text)
                t.column("isIdle", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "todos") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("title", .text).notNull()
                t.column("createdTs", .datetime).notNull()
                t.column("done", .boolean).notNull().defaults(to: false)
                t.column("doneTs", .datetime)
            }
            try db.create(table: "reports") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("kind", .text).notNull()
                t.column("day", .text).notNull()
                t.column("contentMarkdown", .text).notNull()
                t.column("createdTs", .datetime).notNull()
            }
        }
        return m
    }

    public static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    public func saveInterval(_ interval: inout ActivityInterval) throws {
        try dbQueue.write { db in try interval.insert(db) }
    }

    public func intervals(on day: String, calendar: Calendar = .current) throws -> [ActivityInterval] {
        try dbQueue.read { db in
            try ActivityInterval.fetchAll(db, sql: "SELECT * FROM activity_intervals ORDER BY startTs")
                .filter { Store.dayString($0.startTs, calendar: calendar) == day }
        }
    }

    public func intervals(from: Date, to: Date) throws -> [ActivityInterval] {
        try dbQueue.read { db in
            try ActivityInterval
                .filter(Column("startTs") >= from && Column("startTs") <= to)
                .order(Column("startTs"))
                .fetchAll(db)
        }
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter StoreTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/CharlesCore/Store.swift Tests/CharlesCoreTests/StoreTests.swift
git commit -m "feat: add store with migrations and activity CRUD"
```

---

### Task 3: Store — todos and reports CRUD

**Files:**
- Modify: `Sources/CharlesCore/Store.swift`
- Test: `Tests/CharlesCoreTests/StoreTests.swift` (add cases)

**Interfaces:**
- Consumes: `Store`, `Todo`, `Report`, `ReportKind` from Tasks 1–2.
- Produces, added to `Store`:
  - `func addTodo(_ todo: inout Todo) throws`
  - `func setTodoDone(id: Int64, done: Bool, at date: Date) throws`
  - `func deleteTodo(id: Int64) throws`
  - `func openTodos() throws -> [Todo]` (done == false, ordered by createdTs)
  - `func allTodos() throws -> [Todo]` (ordered by createdTs desc)
  - `func saveReport(_ report: inout Report) throws`
  - `func report(kind: ReportKind, day: String) throws -> Report?` (latest for that kind+day)
  - `func recentReports(limit: Int) throws -> [Report]` (ordered by createdTs desc)

- [ ] **Step 1: Add failing tests to `Tests/CharlesCoreTests/StoreTests.swift`**

```swift
extension StoreTests {
    func testTodoLifecycle() throws {
        let store = try Store.inMemory()
        var t = Todo(title: "Ship feature")
        try store.addTodo(&t)
        XCTAssertEqual(try store.openTodos().count, 1)
        try store.setTodoDone(id: t.id!, done: true, at: Date())
        XCTAssertEqual(try store.openTodos().count, 0)
        try store.deleteTodo(id: t.id!)
        XCTAssertEqual(try store.allTodos().count, 0)
    }

    func testReportUpsertFetch() throws {
        let store = try Store.inMemory()
        var r = Report(kind: .evening, day: "2026-08-19", contentMarkdown: "# Done")
        try store.saveReport(&r)
        let got = try store.report(kind: .evening, day: "2026-08-19")
        XCTAssertEqual(got?.contentMarkdown, "# Done")
        XCTAssertNil(try store.report(kind: .morning, day: "2026-08-19"))
        XCTAssertEqual(try store.recentReports(limit: 5).count, 1)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter StoreTests`
Expected: FAIL ("value of type 'Store' has no member 'addTodo'").

- [ ] **Step 3: Add methods to `Store`**

```swift
public extension Store {
    func addTodo(_ todo: inout Todo) throws {
        try dbQueue.write { db in try todo.insert(db) }
    }
    func setTodoDone(id: Int64, done: Bool, at date: Date) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE todos SET done = ?, doneTs = ? WHERE id = ?",
                           arguments: [done, done ? date : nil, id])
        }
    }
    func deleteTodo(id: Int64) throws {
        _ = try dbQueue.write { db in try Todo.deleteOne(db, id: id) }
    }
    func openTodos() throws -> [Todo] {
        try dbQueue.read { db in
            try Todo.filter(Column("done") == false).order(Column("createdTs")).fetchAll(db)
        }
    }
    func allTodos() throws -> [Todo] {
        try dbQueue.read { db in try Todo.order(Column("createdTs").desc).fetchAll(db) }
    }
    func saveReport(_ report: inout Report) throws {
        try dbQueue.write { db in try report.insert(db) }
    }
    func report(kind: ReportKind, day: String) throws -> Report? {
        try dbQueue.read { db in
            try Report.filter(Column("kind") == kind.rawValue && Column("day") == day)
                .order(Column("createdTs").desc).fetchOne(db)
        }
    }
    func recentReports(limit: Int) throws -> [Report] {
        try dbQueue.read { db in try Report.order(Column("createdTs").desc).limit(limit).fetchAll(db) }
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter StoreTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/CharlesCore/Store.swift Tests/CharlesCoreTests/StoreTests.swift
git commit -m "feat: add todo and report persistence"
```

---

### Task 4: IntervalBuilder — merge live samples into intervals

**Files:**
- Create: `Sources/CharlesCore/IntervalBuilder.swift`
- Test: `Tests/CharlesCoreTests/IntervalBuilderTests.swift`

**Interfaces:**
- Consumes: `Sample`, `ActivityInterval` from Task 1.
- Produces:
  - `final class IntervalBuilder` with:
    - `init(idleThreshold: TimeInterval = 180)`
    - `func add(_ sample: Sample) -> ActivityInterval?` — returns a finalized interval when the activity key changes (otherwise nil, extending the current interval's end to the sample's ts).
    - `func flush() -> ActivityInterval?` — finalizes and clears the current interval.
  - Key rule: idle samples (`idleSeconds >= idleThreshold`) collapse to key `"__idle__"` with `isIdle = true`; otherwise key is `"\(bundleId)|\(windowTitle ?? "")|\(tabUrl ?? "")"`.

- [ ] **Step 1: Write failing test `Tests/CharlesCoreTests/IntervalBuilderTests.swift`**

```swift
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
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter IntervalBuilderTests`
Expected: FAIL ("cannot find 'IntervalBuilder'").

- [ ] **Step 3: Write `Sources/CharlesCore/IntervalBuilder.swift`**

```swift
import Foundation

public final class IntervalBuilder {
    private struct Current {
        var key: String
        var interval: ActivityInterval
    }
    private let idleThreshold: TimeInterval
    private var current: Current?

    public init(idleThreshold: TimeInterval = 180) {
        self.idleThreshold = idleThreshold
    }

    private func key(for s: Sample) -> String {
        if s.idleSeconds >= idleThreshold { return "__idle__" }
        return "\(s.bundleId)|\(s.windowTitle ?? "")|\(s.tabUrl ?? "")"
    }

    public func add(_ sample: Sample) -> ActivityInterval? {
        let k = key(for: sample)
        if var cur = current, cur.key == k {
            cur.interval.endTs = sample.ts
            current = cur
            return nil
        }
        let finalized = current?.interval
        let isIdle = (k == "__idle__")
        let interval = ActivityInterval(
            startTs: sample.ts, endTs: sample.ts,
            bundleId: isIdle ? "__idle__" : sample.bundleId,
            appName: isIdle ? "Idle" : sample.appName,
            windowTitle: isIdle ? nil : sample.windowTitle,
            tabTitle: isIdle ? nil : sample.tabTitle,
            tabUrl: isIdle ? nil : sample.tabUrl,
            isIdle: isIdle)
        current = Current(key: k, interval: interval)
        return finalized
    }

    public func flush() -> ActivityInterval? {
        let finalized = current?.interval
        current = nil
        return finalized
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter IntervalBuilderTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/CharlesCore/IntervalBuilder.swift Tests/CharlesCoreTests/IntervalBuilderTests.swift
git commit -m "feat: add interval builder with idle handling"
```

---

### Task 5: Aggregator — intervals to compact summary

**Files:**
- Create: `Sources/CharlesCore/Aggregator.swift`
- Test: `Tests/CharlesCoreTests/AggregatorTests.swift`

**Interfaces:**
- Consumes: `ActivityInterval` from Task 1.
- Produces:
  - `enum Aggregator` with `static func summarize(_ intervals: [ActivityInterval]) -> String`.
  - Behavior: ignores idle intervals; groups active intervals by `appName`; per app outputs total minutes (rounded) and up to 5 distinct window titles / tab URLs; apps ordered by descending total time; returns a plain-text bulleted summary. Empty input returns `"No activity recorded."`.

- [ ] **Step 1: Write failing test `Tests/CharlesCoreTests/AggregatorTests.swift`**

```swift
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
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter AggregatorTests`
Expected: FAIL ("cannot find 'Aggregator'").

- [ ] **Step 3: Write `Sources/CharlesCore/Aggregator.swift`**

```swift
import Foundation

public enum Aggregator {
    public static func summarize(_ intervals: [ActivityInterval]) -> String {
        let active = intervals.filter { !$0.isIdle }
        if active.isEmpty { return "No activity recorded." }

        struct Group { var seconds: TimeInterval = 0; var labels: [String] = [] }
        var groups: [String: Group] = [:]
        for i in active {
            var g = groups[i.appName] ?? Group()
            g.seconds += i.durationSeconds
            let label = i.tabTitle ?? i.tabUrl ?? i.windowTitle
            if let label, !label.isEmpty, !g.labels.contains(label), g.labels.count < 5 {
                g.labels.append(label)
            }
            groups[i.appName] = g
        }

        let ordered = groups.sorted { $0.value.seconds > $1.value.seconds }
        var lines: [String] = []
        for (app, g) in ordered {
            let minutes = Int((g.seconds / 60).rounded())
            var line = "- \(app): \(minutes) min"
            if !g.labels.isEmpty { line += " (" + g.labels.joined(separator: "; ") + ")" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter AggregatorTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/CharlesCore/Aggregator.swift Tests/CharlesCoreTests/AggregatorTests.swift
git commit -m "feat: add activity aggregator"
```

---

### Task 6: AIClient — chat protocol + OpenAI-compatible client + report generator

**Files:**
- Create: `Sources/CharlesCore/AIClient.swift`
- Test: `Tests/CharlesCoreTests/ReportGeneratorTests.swift`

**Interfaces:**
- Consumes: `AISettings`, `ChatMessage`, `Todo` from Task 1.
- Produces:
  - `public protocol ChatCompletionClient { func complete(messages: [ChatMessage]) async throws -> String }`
  - `public final class OpenAICompatibleClient: ChatCompletionClient` with `init(settings: AISettings, session: URLSession = .shared)`; POSTs to `\(baseURL)/v1/chat/completions` with bearer `apiKey`, body `{"model", "messages"}`, parses `choices[0].message.content`. Throws `AIError.http(Int)` on non-200 and `AIError.malformedResponse` if content missing.
  - `public enum AIError: Error, Equatable { case http(Int); case malformedResponse }`
  - `public struct ReportGenerator` with `init(client: ChatCompletionClient)`, `func eveningReport(activitySummary: String) async throws -> String`, `func morningReport(recentSummary: String, todos: [Todo]) async throws -> String`. Each builds a system+user message pair and returns the client's content.

- [ ] **Step 1: Write failing test `Tests/CharlesCoreTests/ReportGeneratorTests.swift`**

```swift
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
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter ReportGeneratorTests`
Expected: FAIL ("cannot find 'ReportGenerator'").

- [ ] **Step 3: Write `Sources/CharlesCore/AIClient.swift`**

```swift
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
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter ReportGeneratorTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/CharlesCore/AIClient.swift Tests/CharlesCoreTests/ReportGeneratorTests.swift
git commit -m "feat: add AI chat client and report generator"
```

---

### Task 7: App bundle scaffolding — MenuBarExtra skeleton + build script

**Files:**
- Modify: `Sources/CharlesDiary/main.swift` (replace stub)
- Create: `Sources/CharlesDiary/AppState.swift`
- Create: `Build/Info.plist`
- Create: `Build/bundle.sh`

**Interfaces:**
- Consumes: `Store`, `AISettings` from CharlesCore.
- Produces:
  - `@MainActor final class AppState: ObservableObject` holding `let store: Store` and `@Published var aiSettings: AISettings`, initialized with a DB at `~/Library/Application Support/CharlesDiary/charles.sqlite` (directory created if missing). API key loaded from Keychain via a `Keychain` helper (`Keychain.get("ai_api_key")`, `Keychain.set`).
  - A runnable `.app` bundle produced by `Build/bundle.sh` at `./build/CharlesDiary.app`.

- [ ] **Step 1: Write `Sources/CharlesDiary/AppState.swift`**

```swift
import Foundation
import CharlesCore

@MainActor
final class AppState: ObservableObject {
    let store: Store
    @Published var aiSettings: AISettings

    init() {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CharlesDiary", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dbPath = dir.appendingPathComponent("charles.sqlite").path
        // Store.open throws only on unrecoverable DB errors; crash early is acceptable at launch.
        self.store = try! Store.open(path: dbPath)

        var settings = AISettings.deepseekDefault
        settings.apiKey = Keychain.get("ai_api_key") ?? ""
        if let saved = UserDefaults.standard.string(forKey: "ai_base_url") { settings.baseURL = saved }
        if let saved = UserDefaults.standard.string(forKey: "ai_model") { settings.model = saved }
        self.aiSettings = settings
    }

    func saveAISettings(_ s: AISettings) {
        aiSettings = s
        UserDefaults.standard.set(s.baseURL, forKey: "ai_base_url")
        UserDefaults.standard.set(s.model, forKey: "ai_model")
        Keychain.set("ai_api_key", value: s.apiKey)
    }
}

enum Keychain {
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func set(_ key: String, value: String) {
        let del: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                  kSecAttrAccount as String: key]
        SecItemDelete(del as CFDictionary)
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                  kSecAttrAccount as String: key,
                                  kSecValueData as String: Data(value.utf8)]
        SecItemAdd(add as CFDictionary, nil)
    }
}
```

- [ ] **Step 2: Replace `Sources/CharlesDiary/main.swift` with the MenuBarExtra app**

```swift
import SwiftUI

@main
struct CharlesDiaryApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra("Charles Diary", systemImage: "calendar.day.timeline.left") {
            ContentView()
                .environmentObject(state)
                .frame(width: 420, height: 520)
        }
        .menuBarExtraStyle(.window)
    }
}

struct ContentView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        TabView {
            Text("Today").tabItem { Label("Today", systemImage: "clock") }
            Text("Reports").tabItem { Label("Reports", systemImage: "doc.text") }
            Text("Todos").tabItem { Label("Todos", systemImage: "checklist") }
            Text("Settings").tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .padding(8)
    }
}
```

- [ ] **Step 3: Write `Build/Info.plist`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>CharlesDiary</string>
  <key>CFBundleDisplayName</key><string>Charles Diary</string>
  <key>CFBundleIdentifier</key><string>com.charles.diary</string>
  <key>CFBundleExecutable</key><string>CharlesDiary</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Charles Diary reads the active Google Chrome tab title and URL to log your activity.</string>
</dict>
</plist>
```

- [ ] **Step 4: Write `Build/bundle.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="build/CharlesDiary.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Build/Info.plist "$APP/Contents/Info.plist"
cp ".build/release/CharlesDiary" "$APP/Contents/MacOS/CharlesDiary"
# Ad-hoc sign so Accessibility/Automation grants stay stable and notifications work.
codesign --force --deep --sign - "$APP"
echo "Built $APP"
```

- [ ] **Step 5: Make executable, build the bundle, and launch to verify the menu-bar icon appears**

Run:
```bash
chmod +x Build/bundle.sh && ./Build/bundle.sh && open build/CharlesDiary.app
```
Expected: Build succeeds; a calendar/timeline icon appears in the menu bar; clicking it shows a 4-tab window (Today/Reports/Todos/Settings). No Dock icon (LSUIElement).

- [ ] **Step 6: Commit**

```bash
git add Sources/CharlesDiary Build
git commit -m "feat: menu bar app skeleton with bundle build script"
```

---

### Task 8: PermissionsManager + live Sampler

**Files:**
- Create: `Sources/CharlesDiary/PermissionsManager.swift`
- Create: `Sources/CharlesDiary/Sampler.swift`
- Modify: `Sources/CharlesDiary/AppState.swift` (own a `Sampler`, start it after launch)

**Interfaces:**
- Consumes: `Store`, `Sample`, `IntervalBuilder`, `ActivityInterval` from CharlesCore; `AppState.store`.
- Produces:
  - `enum PermissionsManager` with `static func hasAccessibility() -> Bool`, `static func requestAccessibility()`, `static func requestNotifications() async`.
  - `final class Sampler` with `init(store: Store, interval: TimeInterval = 5, idleThreshold: TimeInterval = 180, excludedBundleIDs: Set<String> = [])`, `func start()`, `func stop()`. On each tick it builds a `Sample` (frontmost app via `NSWorkspace`, window title via AX, Chrome tab via AppleScript, idle via `CGEventSource`), feeds `IntervalBuilder`, and persists finalized intervals via `store.saveInterval`.
  - `AppState` gains `let sampler: Sampler`, `@Published var isSampling: Bool`, `func startSampling()`, `func stopSampling()`.

- [ ] **Step 1: Write `Sources/CharlesDiary/PermissionsManager.swift`**

```swift
import AppKit
import ApplicationServices
import UserNotifications

enum PermissionsManager {
    static func hasAccessibility() -> Bool {
        AXIsProcessTrusted()
    }
    static func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }
    static func requestNotifications() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])
    }
}
```

- [ ] **Step 2: Write `Sources/CharlesDiary/Sampler.swift`**

```swift
import AppKit
import ApplicationServices
import CoreGraphics
import CharlesCore

final class Sampler {
    private let store: Store
    private let interval: TimeInterval
    private let idleThreshold: TimeInterval
    private let excluded: Set<String>
    private let builder: IntervalBuilder
    private var timer: Timer?

    init(store: Store, interval: TimeInterval = 5, idleThreshold: TimeInterval = 180,
         excludedBundleIDs: Set<String> = []) {
        self.store = store
        self.interval = interval
        self.idleThreshold = idleThreshold
        self.excluded = excludedBundleIDs
        self.builder = IntervalBuilder(idleThreshold: idleThreshold)
    }

    func start() {
        stop()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if var finalized = builder.flush() { try? store.saveInterval(&finalized) }
    }

    private func tick() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let bundleId = app.bundleIdentifier ?? "unknown"
        let appName = app.localizedName ?? bundleId
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .init(rawValue: ~0)!)

        var windowTitle: String? = nil
        var tabTitle: String? = nil
        var tabUrl: String? = nil
        if !excluded.contains(bundleId) {
            windowTitle = Self.frontWindowTitle(pid: app.processIdentifier)
            if bundleId == "com.google.Chrome" {
                (tabTitle, tabUrl) = Self.chromeActiveTab()
            }
        }

        let sample = Sample(ts: Date(), bundleId: bundleId, appName: appName,
                            windowTitle: windowTitle, tabTitle: tabTitle, tabUrl: tabUrl,
                            idleSeconds: idle)
        if var finalized = builder.add(sample) {
            try? store.saveInterval(&finalized)
        }
    }

    private static func frontWindowTitle(pid: pid_t) -> String? {
        let appEl = AXUIElementCreateApplication(pid)
        var win: AnyObject?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &win) == .success,
              let window = win else { return nil }
        var title: AnyObject?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }

    private static func chromeActiveTab() -> (String?, String?) {
        let src = """
        tell application "Google Chrome"
            if (count of windows) = 0 then return ""
            set t to title of active tab of front window
            set u to URL of active tab of front window
            return t & "\\n" & u
        end tell
        """
        guard let script = NSAppleScript(source: src) else { return (nil, nil) }
        var err: NSDictionary?
        let out = script.executeAndReturnError(&err).stringValue ?? ""
        if err != nil { return (nil, nil) }
        let parts = out.components(separatedBy: "\n")
        let title = parts.first
        let url = parts.count > 1 ? parts[1] : nil
        return (title?.isEmpty == true ? nil : title, url?.isEmpty == true ? nil : url)
    }
}
```

Note: `CGEventSource.secondsSinceLastEventType` with `.init(rawValue: ~0)` is the documented "any event type" sentinel (`kCGAnyInputEventType`).

- [ ] **Step 3: Wire the sampler into `AppState`** — add to `AppState`:

```swift
    let sampler: Sampler
    @Published var isSampling = false

    func startSampling() { sampler.start(); isSampling = true }
    func stopSampling() { sampler.stop(); isSampling = false }
```

Initialize `sampler` in `init()` after `store` is set:

```swift
        self.sampler = Sampler(store: store)
```

- [ ] **Step 4: Trigger permission prompts + auto-start sampling on launch** — in `CharlesDiaryApp`, add an `.onAppear` on `ContentView`:

```swift
        .onAppear {
            PermissionsManager.requestAccessibility()
            Task { await PermissionsManager.requestNotifications() }
            state.startSampling()
        }
```

- [ ] **Step 5: Rebuild, grant Accessibility, and verify rows are written**

Run:
```bash
./Build/bundle.sh && open build/CharlesDiary.app
```
Then: grant Accessibility when prompted (System Settings ▸ Privacy & Security ▸ Accessibility), switch between a few apps and Chrome for ~30s, then inspect:
```bash
sqlite3 "$HOME/Library/Application Support/CharlesDiary/charles.sqlite" "SELECT appName, windowTitle, tabUrl, isIdle FROM activity_intervals ORDER BY id DESC LIMIT 10;"
```
Expected: recent rows show real app names, window titles, and (for Chrome) a tab URL. Approve the Automation prompt for Chrome the first time it appears.

- [ ] **Step 6: Commit**

```bash
git add Sources/CharlesDiary
git commit -m "feat: live sampler and permissions handling"
```

---

### Task 9: Scheduler + report generation + notifications

**Files:**
- Create: `Sources/CharlesDiary/Scheduler.swift`
- Modify: `Sources/CharlesDiary/AppState.swift` (own scheduler, expose manual generate)

**Interfaces:**
- Consumes: `Store`, `Aggregator`, `ReportGenerator`, `OpenAICompatibleClient`, `Report`, `ReportKind`, `AISettings` from CharlesCore; `AppState`.
- Produces:
  - `AppState` gains:
    - `func generateEveningReport() async -> Result<Report, Error>`
    - `func generateMorningReport() async -> Result<Report, Error>`
    - both aggregate from `store`, call `ReportGenerator` with a fresh `OpenAICompatibleClient(settings: aiSettings)`, save the `Report`, post a notification, and return it.
  - `final class Scheduler` with `init(morning: DateComponents, evening: DateComponents, onMorning: @escaping () -> Void, onEvening: @escaping () -> Void)`, `func start()`, `func stop()`. Uses a 60s repeating timer; fires each callback once per day when the current time reaches the configured hour:minute.

- [ ] **Step 1: Write `Sources/CharlesDiary/Scheduler.swift`**

```swift
import Foundation
import UserNotifications

final class Scheduler {
    private let morning: DateComponents
    private let evening: DateComponents
    private let onMorning: () -> Void
    private let onEvening: () -> Void
    private var timer: Timer?
    private var lastMorningDay: String?
    private var lastEveningDay: String?

    init(morning: DateComponents, evening: DateComponents,
         onMorning: @escaping () -> Void, onEvening: @escaping () -> Void) {
        self.morning = morning; self.evening = evening
        self.onMorning = onMorning; self.onEvening = onEvening
    }

    func start() {
        stop()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() { timer?.invalidate(); timer = nil }

    private func tick() {
        let cal = Calendar.current
        let now = Date()
        let day = { () -> String in
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: now)
        }()
        let comps = cal.dateComponents([.hour, .minute], from: now)
        if comps.hour == morning.hour, comps.minute == morning.minute, lastMorningDay != day {
            lastMorningDay = day; onMorning()
        }
        if comps.hour == evening.hour, comps.minute == evening.minute, lastEveningDay != day {
            lastEveningDay = day; onEvening()
        }
    }

    static func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
```

- [ ] **Step 2: Add report generation to `AppState`**

```swift
import CharlesCore

extension AppState {
    func generateEveningReport() async -> Result<Report, Error> {
        do {
            let day = Store.dayString(Date())
            let intervals = try store.intervals(on: day)
            let summary = Aggregator.summarize(intervals)
            let gen = ReportGenerator(client: OpenAICompatibleClient(settings: aiSettings))
            let content = try await gen.eveningReport(activitySummary: summary)
            var report = Report(kind: .evening, day: day, contentMarkdown: content)
            try store.saveReport(&report)
            Scheduler.notify(title: "Evening review ready", body: "Tap the menu bar to see what you did today.")
            return .success(report)
        } catch { return .failure(error) }
    }

    func generateMorningReport() async -> Result<Report, Error> {
        do {
            let today = Date()
            let day = Store.dayString(today)
            let from = Calendar.current.date(byAdding: .day, value: -3, to: today)!
            let intervals = try store.intervals(from: from, to: today)
            let summary = Aggregator.summarize(intervals)
            let todos = try store.openTodos()
            let gen = ReportGenerator(client: OpenAICompatibleClient(settings: aiSettings))
            let content = try await gen.morningReport(recentSummary: summary, todos: todos)
            var report = Report(kind: .morning, day: day, contentMarkdown: content)
            try store.saveReport(&report)
            Scheduler.notify(title: "Morning plan ready", body: "Tap the menu bar to see today's plan.")
            return .success(report)
        } catch { return .failure(error) }
    }
}
```

- [ ] **Step 3: Own and start the scheduler in `AppState.init()`** (append after sampler init):

```swift
        self.scheduler = Scheduler(
            morning: DateComponents(hour: 8, minute: 0),
            evening: DateComponents(hour: 21, minute: 0),
            onMorning: {}, onEvening: {})
```

Then after `init` completes, wire callbacks and start (add a `func startScheduler()` and call it from the app's `onAppear`):

```swift
    func startScheduler() {
        scheduler = Scheduler(
            morning: DateComponents(hour: 8, minute: 0),
            evening: DateComponents(hour: 21, minute: 0),
            onMorning: { [weak self] in Task { _ = await self?.generateMorningReport() } },
            onEvening: { [weak self] in Task { _ = await self?.generateEveningReport() } })
        scheduler.start()
    }
```

Declare `var scheduler: Scheduler` (var so it can be reassigned in `startScheduler`). Call `state.startScheduler()` inside the existing `.onAppear`.

- [ ] **Step 4: Rebuild and verify manual generation end-to-end**

Run:
```bash
./Build/bundle.sh && open build/CharlesDiary.app
```
This task's UI trigger comes in Task 10; for now verify compilation and that scheduling starts without crashing. To smoke-test generation before the button exists, temporarily lower the evening time in `startScheduler` to the next minute, rebuild, and confirm a notification fires and a row appears:
```bash
sqlite3 "$HOME/Library/Application Support/CharlesDiary/charles.sqlite" "SELECT kind, day, substr(contentMarkdown,1,40) FROM reports ORDER BY id DESC LIMIT 3;"
```
Expected: an evening report row exists and a notification appeared (requires a valid API key set — see Task 10; if key is empty this returns an `.http(401)` failure, which is acceptable at this step). Restore the real time (21:00) afterward.

- [ ] **Step 5: Commit**

```bash
git add Sources/CharlesDiary
git commit -m "feat: scheduler, report generation, and notifications"
```

---

### Task 10: UI views — Today, Reports, Todos, Settings

**Files:**
- Create: `Sources/CharlesDiary/Views/TodayView.swift`
- Create: `Sources/CharlesDiary/Views/ReportsView.swift`
- Create: `Sources/CharlesDiary/Views/TodosView.swift`
- Create: `Sources/CharlesDiary/Views/SettingsView.swift`
- Modify: `Sources/CharlesDiary/main.swift` (replace placeholder tab contents)

**Interfaces:**
- Consumes: `AppState` (store, aiSettings, generate*, saveAISettings, isSampling, start/stopSampling); `ActivityInterval`, `Todo`, `Report`, `AISettings` from CharlesCore.
- Produces: four SwiftUI views bound to `AppState`, wired into the `TabView` in `ContentView`.

- [ ] **Step 1: Write `Sources/CharlesDiary/Views/TodayView.swift`**

```swift
import SwiftUI
import CharlesCore

struct TodayView: View {
    @EnvironmentObject var state: AppState
    @State private var intervals: [ActivityInterval] = []

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Today").font(.headline)
                Spacer()
                Button(state.isSampling ? "Pause" : "Resume") {
                    state.isSampling ? state.stopSampling() : state.startSampling()
                }
            }
            List(intervals) { i in
                VStack(alignment: .leading) {
                    Text(i.isIdle ? "Idle" : i.appName).bold()
                    if let label = i.tabTitle ?? i.tabUrl ?? i.windowTitle {
                        Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text("\(Int(i.durationSeconds/60)) min").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .onAppear(perform: reload)
    }

    private func reload() {
        intervals = (try? state.store.intervals(on: Store.dayString(Date())))?.reversed().map { $0 } ?? []
    }
}
```

- [ ] **Step 2: Write `Sources/CharlesDiary/Views/ReportsView.swift`**

```swift
import SwiftUI
import CharlesCore

struct ReportsView: View {
    @EnvironmentObject var state: AppState
    @State private var reports: [Report] = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Reports").font(.headline)
                Spacer()
                Button("Evening now") { generate(.evening) }.disabled(busy)
                Button("Morning now") { generate(.morning) }.disabled(busy)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            List(reports) { r in
                VStack(alignment: .leading) {
                    Text("\(r.kind.rawValue.capitalized) — \(r.day)").bold()
                    Text(r.contentMarkdown).font(.caption)
                }
            }
        }
        .padding(8)
        .onAppear(perform: reload)
    }

    private func reload() { reports = (try? state.store.recentReports(limit: 20)) ?? [] }

    private func generate(_ kind: ReportKind) {
        busy = true; error = nil
        Task {
            let result = kind == .evening ? await state.generateEveningReport()
                                          : await state.generateMorningReport()
            switch result {
            case .success: reload()
            case .failure(let e): error = "\(e)"
            }
            busy = false
        }
    }
}
```

- [ ] **Step 3: Write `Sources/CharlesDiary/Views/TodosView.swift`**

```swift
import SwiftUI
import CharlesCore

struct TodosView: View {
    @EnvironmentObject var state: AppState
    @State private var todos: [Todo] = []
    @State private var newTitle = ""

    var body: some View {
        VStack(alignment: .leading) {
            Text("Todos").font(.headline)
            HStack {
                TextField("New todo", text: $newTitle)
                Button("Add") { add() }.disabled(newTitle.isEmpty)
            }
            List {
                ForEach(todos) { t in
                    HStack {
                        Button {
                            try? state.store.setTodoDone(id: t.id!, done: !t.done, at: Date()); reload()
                        } label: {
                            Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.plain)
                        Text(t.title).strikethrough(t.done)
                        Spacer()
                        Button(role: .destructive) {
                            try? state.store.deleteTodo(id: t.id!); reload()
                        } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(8)
        .onAppear(perform: reload)
    }

    private func reload() { todos = (try? state.store.allTodos()) ?? [] }
    private func add() {
        var t = Todo(title: newTitle)
        try? state.store.addTodo(&t); newTitle = ""; reload()
    }
}
```

- [ ] **Step 4: Write `Sources/CharlesDiary/Views/SettingsView.swift`**

```swift
import SwiftUI
import CharlesCore

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""

    var body: some View {
        Form {
            Section("AI Provider (OpenAI-compatible)") {
                TextField("Base URL", text: $baseURL)
                SecureField("API Key", text: $apiKey)
                TextField("Model", text: $model)
                Button("Save") {
                    state.saveAISettings(AISettings(baseURL: baseURL, apiKey: apiKey, model: model))
                }
            }
            Section("Permissions") {
                Text(PermissionsManager.hasAccessibility() ? "Accessibility: granted" : "Accessibility: NOT granted")
                Button("Request Accessibility") { PermissionsManager.requestAccessibility() }
            }
        }
        .padding(8)
        .onAppear {
            baseURL = state.aiSettings.baseURL
            apiKey = state.aiSettings.apiKey
            model = state.aiSettings.model
        }
    }
}
```

- [ ] **Step 5: Wire views into `ContentView` in `main.swift`** — replace the four placeholder `Text(...)` tab items:

```swift
        TabView {
            TodayView().tabItem { Label("Today", systemImage: "clock") }
            ReportsView().tabItem { Label("Reports", systemImage: "doc.text") }
            TodosView().tabItem { Label("Todos", systemImage: "checklist") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }
```

- [ ] **Step 6: Rebuild and verify the full loop**

Run:
```bash
./Build/bundle.sh && open build/CharlesDiary.app
```
Then manually verify:
1. Settings: enter DeepSeek base URL, a real API key, model `deepseek-chat`, Save.
2. Todos: add two todos; toggle one done; delete one.
3. Today: see the live activity timeline; Pause/Resume toggles sampling.
4. Reports: click "Evening now" → within a few seconds a report appears; click "Morning now" → a plan appears referencing your todos. A system notification fires for each.

Expected: all four flows work; reports are AI-generated Markdown; failures (e.g. bad key) show a red error line rather than crashing.

- [ ] **Step 7: Commit**

```bash
git add Sources/CharlesDiary
git commit -m "feat: menu bar UI for today, reports, todos, settings"
```

---

## Self-Review

**Spec coverage:**
- Sampler (active app / window title / Chrome tab, 5s, idle, exclude list) → Tasks 4, 8. ✓
- Store / SQLite (intervals, todos, reports) → Tasks 2, 3. ✓
- Todo input → Tasks 3, 10. ✓
- AI analysis (configurable OpenAI-compatible, evening/morning, DeepSeek default) → Tasks 1, 6, 9, 10. ✓
- Scheduler + notifications (21:00 / 08:00) → Task 9. ✓
- Menu-bar UI (Today / Reports / Todos / Settings) → Tasks 7, 10. ✓
- Permissions + privacy (accessibility/automation/notifications, pause, exclude list, Keychain key) → Tasks 7, 8, 10. ✓

Note: the exclude-list is honored by `Sampler` (Task 8) but has no settings UI in this plan; it is constructor-configurable. A settings UI for exclusions is deferred (documented as post-scope in the spec §8).

**Placeholder scan:** No TBD/TODO/"handle edge cases" left; every code step contains real code.

**Type consistency:** `Store.dayString`, `saveInterval`, `intervals(on:)`, `intervals(from:to:)`, `openTodos`, `recentReports`, `saveReport`, `report(kind:day:)`, `ReportGenerator.eveningReport(activitySummary:)`, `morningReport(recentSummary:todos:)`, `ChatCompletionClient.complete(messages:)`, `Aggregator.summarize(_:)`, `IntervalBuilder.add(_:)/flush()` are used consistently across tasks.
