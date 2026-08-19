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
