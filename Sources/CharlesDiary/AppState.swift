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
            onMorning: { [weak self] in Task { _ = await self?.generateMorningReport() } },
            onEvening: { [weak self] in Task { _ = await self?.generateEveningReport() } })
        scheduler.start()
    }

    func saveAISettings(_ s: AISettings) {
        aiSettings = s
        UserDefaults.standard.set(s.baseURL, forKey: "ai_base_url")
        UserDefaults.standard.set(s.model, forKey: "ai_model")
        Keychain.set("ai_api_key", value: s.apiKey)
    }
}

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
