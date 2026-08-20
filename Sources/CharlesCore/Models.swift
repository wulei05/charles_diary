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

public enum ReportKind: String, Codable { case morning, evening, weekly }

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

/// A user-configured shell command whose output enriches the daily reports.
public struct CLISource: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Equatable {
    public var id: Int64?
    public var label: String
    public var command: String
    public var enabled: Bool
    public var createdTs: Date
    public static let databaseTableName = "cli_sources"
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
    public init(id: Int64? = nil, label: String, command: String, enabled: Bool = true, createdTs: Date = Date()) {
        self.id = id; self.label = label; self.command = command; self.enabled = enabled; self.createdTs = createdTs
    }
}
