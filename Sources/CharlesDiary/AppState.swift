import Foundation
import CharlesCore

@MainActor
final class AppState: ObservableObject {
    let store: Store
    @Published var aiSettings: AISettings
    let sampler: Sampler
    @Published var isSampling = false
    var scheduler: Scheduler

    init() {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CharlesDiary", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dbPath = dir.appendingPathComponent("charles.sqlite").path
        // Store.open throws only on unrecoverable DB errors; crash early is acceptable at launch.
        self.store = try! Store.open(path: dbPath)
        self.sampler = Sampler(store: self.store)

        var settings = AISettings.deepseekDefault
        settings.apiKey = Keychain.get("ai_api_key") ?? ""
        if let saved = UserDefaults.standard.string(forKey: "ai_base_url") { settings.baseURL = saved }
        if let saved = UserDefaults.standard.string(forKey: "ai_model") { settings.model = saved }
        self.aiSettings = settings

        self.scheduler = Scheduler(
            morning: DateComponents(hour: 8, minute: 0),
            evening: DateComponents(hour: 21, minute: 0),
            onMorning: {}, onEvening: {})
    }

    func startSampling() { sampler.start(); isSampling = true }
    func stopSampling() { sampler.stop(); isSampling = false }

    func startScheduler() {
        scheduler = Scheduler(
            morning: DateComponents(hour: 8, minute: 0),
            evening: DateComponents(hour: 21, minute: 0),
            weeklyWeekday: 1, weeklyHour: 21, weeklyMinute: 0,   // Sunday 21:00
            onMorning: { [weak self] in Task { _ = await self?.generateMorningReport() } },
            onEvening: { [weak self] in Task { _ = await self?.generateEveningReport() } },
            onWeekly: { [weak self] in Task { _ = await self?.generateWeeklyReport() } })
        scheduler.start()
    }

    func saveAISettings(_ s: AISettings) {
        aiSettings = s
        UserDefaults.standard.set(s.baseURL, forKey: "ai_base_url")
        UserDefaults.standard.set(s.model, forKey: "ai_model")
        Keychain.set("ai_api_key", value: s.apiKey)
    }
}

/// Result of running one CLI data source during report generation.
struct CLISourceRun {
    let label: String
    let output: String
    let timedOut: Bool
}

extension AppState {
    /// Runs all enabled CLI data sources off the main thread, one run per source.
    func runCLISources() async -> [CLISourceRun] {
        let sources = (try? store.enabledCLISources()) ?? []
        guard !sources.isEmpty else { return [] }
        return await Task.detached(priority: .utility) {
            sources.map { s in
                let r = CLIRunner.run(command: s.command)
                return CLISourceRun(label: s.label, output: r.timedOut ? "" : r.output, timedOut: r.timedOut)
            }
        }.value
    }

    /// Markdown block of CLI outputs appended to the activity summary sent to the AI.
    func contextBlock(from runs: [CLISourceRun]) -> String {
        guard !runs.isEmpty else { return "" }
        let blocks = runs.map { run -> String in
            let body = run.timedOut ? "(timed out)" : (run.output.isEmpty ? "(no output)" : run.output)
            return "### \(run.label)\n\(body)"
        }
        return "\n\n## Extra context from tools\n" + blocks.joined(separator: "\n\n")
    }

    /// Deterministic "data sources" footer appended to the saved report.
    func sourcesFooter(activityCount: Int, runs: [CLISourceRun]) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        var lines = ["", "---", "**数据来源** · \(df.string(from: Date()))",
                     "- 🖥️ 活动记录：\(activityCount) 段活动"]
        for run in runs {
            let status = run.timedOut ? "⏱ 超时" : (run.output.isEmpty ? "— 无输出" : "✓ 有内容")
            lines.append("- 🔌 \(run.label)：\(status)")
        }
        return lines.joined(separator: "\n")
    }

    func generateEveningReport() async -> Result<Report, Error> {
        do {
            let day = Store.dayString(Date())
            let intervals = try store.intervals(on: day)
            let runs = await runCLISources()
            let summary = Aggregator.summarize(intervals) + contextBlock(from: runs)
            let gen = ReportGenerator(client: OpenAICompatibleClient(settings: aiSettings))
            let content = try await gen.eveningReport(activitySummary: summary)
            let footer = sourcesFooter(activityCount: intervals.filter { !$0.isIdle }.count, runs: runs)
            var report = Report(kind: .evening, day: day, contentMarkdown: content + "\n" + footer)
            try store.saveReport(&report)
            Scheduler.notify(title: "Evening review ready", body: "Tap the menu bar to see what you did today.")
            return .success(report)
        } catch { return .failure(error) }
    }

    func generateWeeklyReport() async -> Result<Report, Error> {
        do {
            let today = Date()
            let day = Store.dayString(today)
            let from = Calendar.current.date(byAdding: .day, value: -7, to: today)!
            let fromDay = Store.dayString(from)
            let intervals = try store.intervals(from: from, to: today)
            let activitySummary = Aggregator.summarize(intervals)
            // This week's daily reviews (morning/evening), oldest first, each capped.
            let weekly = try store.recentReports(limit: 200)
                .filter { $0.kind != .weekly && $0.day >= fromDay }
                .sorted { $0.day < $1.day }
            let dailyReports = weekly.isEmpty ? "(none)"
                : weekly.map { "### \($0.day) \($0.kind.rawValue)\n\(String($0.contentMarkdown.prefix(1200)))" }
                    .joined(separator: "\n\n")
            let gen = ReportGenerator(client: OpenAICompatibleClient(settings: aiSettings))
            let content = try await gen.weeklyReport(activitySummary: activitySummary, dailyReports: dailyReports)
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH:mm"
            let footer = "\n\n---\n**数据来源** · \(df.string(from: Date()))\n"
                + "- 🖥️ 活动记录：\(intervals.filter { !$0.isIdle }.count) 段活动（近 7 天）\n"
                + "- 📄 本周日报：\(weekly.count) 篇"
            var report = Report(kind: .weekly, day: day, contentMarkdown: content + footer)
            try store.saveReport(&report)
            Scheduler.notify(title: "Weekly summary ready", body: "Tap to see your week in review.")
            return .success(report)
        } catch { return .failure(error) }
    }

    func generateMorningReport() async -> Result<Report, Error> {
        do {
            let today = Date()
            let day = Store.dayString(today)
            let from = Calendar.current.date(byAdding: .day, value: -3, to: today)!
            let intervals = try store.intervals(from: from, to: today)
            let runs = await runCLISources()
            let summary = Aggregator.summarize(intervals) + contextBlock(from: runs)
            let todos = try store.openTodos()
            let gen = ReportGenerator(client: OpenAICompatibleClient(settings: aiSettings))
            let content = try await gen.morningReport(recentSummary: summary, todos: todos)
            let footer = sourcesFooter(activityCount: intervals.filter { !$0.isIdle }.count, runs: runs)
            var report = Report(kind: .morning, day: day, contentMarkdown: content + "\n" + footer)
            try store.saveReport(&report)
            Scheduler.notify(title: "Morning plan ready", body: "Tap the menu bar to see today's plan.")
            return .success(report)
        } catch { return .failure(error) }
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
