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
