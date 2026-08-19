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
    private let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
    }()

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
        let day = dayFormatter.string(from: now)

        // Build today's target Date for morning
        var morningComps = cal.dateComponents([.year, .month, .day], from: now)
        morningComps.hour = morning.hour; morningComps.minute = morning.minute; morningComps.second = 0
        if let morningTarget = cal.date(from: morningComps),
           now >= morningTarget, lastMorningDay != day {
            lastMorningDay = day; onMorning()
        }

        // Build today's target Date for evening
        var eveningComps = cal.dateComponents([.year, .month, .day], from: now)
        eveningComps.hour = evening.hour; eveningComps.minute = evening.minute; eveningComps.second = 0
        if let eveningTarget = cal.date(from: eveningComps),
           now >= eveningTarget, lastEveningDay != day {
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
