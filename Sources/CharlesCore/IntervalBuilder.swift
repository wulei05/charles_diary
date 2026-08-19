import Foundation

public final class IntervalBuilder {
    private struct Current {
        var key: String
        var interval: ActivityInterval
    }
    private let idleThreshold: TimeInterval
    private var current: Current?

    public init(idleThreshold: TimeInterval = 180) {
        self.idleThreshold = idleThreshold
    }

    private func key(for s: Sample) -> String {
        if s.idleSeconds >= idleThreshold { return "__idle__" }
        return "\(s.bundleId)|\(s.windowTitle ?? "")|\(s.tabUrl ?? "")"
    }

    public func add(_ sample: Sample) -> ActivityInterval? {
        let k = key(for: sample)
        if var cur = current, cur.key == k {
            cur.interval.endTs = sample.ts
            current = cur
            return nil
        }
        var finalized = current?.interval
        finalized?.endTs = sample.ts
        let isIdle = (k == "__idle__")
        let interval = ActivityInterval(
            startTs: sample.ts, endTs: sample.ts,
            bundleId: isIdle ? "__idle__" : sample.bundleId,
            appName: isIdle ? "Idle" : sample.appName,
            windowTitle: isIdle ? nil : sample.windowTitle,
            tabTitle: isIdle ? nil : sample.tabTitle,
            tabUrl: isIdle ? nil : sample.tabUrl,
            isIdle: isIdle)
        current = Current(key: k, interval: interval)
        return finalized
    }

    public func flush() -> ActivityInterval? {
        let finalized = current?.interval
        current = nil
        return finalized
    }
}
