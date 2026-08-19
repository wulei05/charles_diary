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
