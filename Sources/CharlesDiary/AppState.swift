import Foundation
import CharlesCore

@MainActor
final class AppState: ObservableObject {
    let store: Store
    @Published var aiSettings: AISettings
    let sampler: Sampler
    @Published var isSampling = false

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
    }

    func startSampling() { sampler.start(); isSampling = true }
    func stopSampling() { sampler.stop(); isSampling = false }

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
