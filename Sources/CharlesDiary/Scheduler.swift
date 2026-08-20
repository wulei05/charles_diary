import Foundation
import UserNotifications

final class Scheduler {
    private let morning: DateComponents
    private let evening: DateComponents
    private let weeklyWeekday: Int      // Calendar weekday: 1=Sun … 7=Sat
    private let weeklyHour: Int
    private let weeklyMinute: Int
    private let onMorning: () -> Void
    private let onEvening: () -> Void
    private let onWeekly: () -> Void
    private var timer: Timer?
    private var lastMorningDay: String?
    private var lastEveningDay: String?
    private var lastWeeklyKey: String?
    private let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    init(morning: DateComponents, evening: DateComponents,
         weeklyWeekday: Int = 1, weeklyHour: Int = 21, weeklyMinute: Int = 0,
         onMorning: @escaping () -> Void, onEvening: @escaping () -> Void,
         onWeekly: @escaping () -> Void = {}) {
        self.morning = morning; self.evening = evening
        self.weeklyWeekday = weeklyWeekday; self.weeklyHour = weeklyHour; self.weeklyMinute = weeklyMinute
        self.onMorning = onMorning; self.onEvening = onEvening; self.onWeekly = onWeekly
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

        var morningComps = cal.dateComponents([.year, .month, .day], from: now)
        morningComps.hour = morning.hour; morningComps.minute = morning.minute; morningComps.second = 0
        if let morningTarget = cal.date(from: morningComps),
           now >= morningTarget, lastMorningDay != day {
            lastMorningDay = day; onMorning()
        }

        var eveningComps = cal.dateComponents([.year, .month, .day], from: now)
        eveningComps.hour = evening.hour; eveningComps.minute = evening.minute; eveningComps.second = 0
        if let eveningTarget = cal.date(from: eveningComps),
           now >= eveningTarget, lastEveningDay != day {
            lastEveningDay = day; onEvening()
        }

        // Weekly: fire once per ISO week at/after the configured weekday+time
        // (catches up if the app wasn't open exactly at that moment).
        var weeklyComps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        weeklyComps.weekday = weeklyWeekday
        weeklyComps.hour = weeklyHour; weeklyComps.minute = weeklyMinute; weeklyComps.second = 0
        let weekKey = "\(weeklyComps.yearForWeekOfYear ?? 0)-W\(weeklyComps.weekOfYear ?? 0)"
        if let weeklyTarget = cal.date(from: weeklyComps),
           now >= weeklyTarget, lastWeeklyKey != weekKey {
            lastWeeklyKey = weekKey; onWeekly()
        }
    }

    static func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
