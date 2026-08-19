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
