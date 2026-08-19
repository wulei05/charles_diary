import AppKit
import ApplicationServices
import CoreGraphics
import CharlesCore

final class Sampler {
    private let store: Store
    private let interval: TimeInterval
    private let idleThreshold: TimeInterval
    private let excluded: Set<String>
    private let builder: IntervalBuilder
    private var timer: Timer?

    init(store: Store, interval: TimeInterval = 5, idleThreshold: TimeInterval = 180,
         excludedBundleIDs: Set<String> = []) {
        self.store = store
        self.interval = interval
        self.idleThreshold = idleThreshold
        self.excluded = excludedBundleIDs
        self.builder = IntervalBuilder(idleThreshold: idleThreshold)
    }

    func start() {
        stop()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if var finalized = builder.flush() { try? store.saveInterval(&finalized) }
    }

    private func tick() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let bundleId = app.bundleIdentifier ?? "unknown"
        let appName = app.localizedName ?? bundleId
        // kCGAnyInputEventType sentinel: raw value 0xFFFFFFFF (UInt32.max)
        let idle = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: CGEventType(rawValue: UInt32.max)!
        )

        var windowTitle: String? = nil
        var tabTitle: String? = nil
        var tabUrl: String? = nil
        if !excluded.contains(bundleId) {
            windowTitle = Self.frontWindowTitle(pid: app.processIdentifier)
            if bundleId == "com.google.Chrome" {
                (tabTitle, tabUrl) = Self.chromeActiveTab()
            }
        }

        let sample = Sample(ts: Date(), bundleId: bundleId, appName: appName,
                            windowTitle: windowTitle, tabTitle: tabTitle, tabUrl: tabUrl,
                            idleSeconds: idle)
        if var finalized = builder.add(sample) {
            try? store.saveInterval(&finalized)
        }
    }

    private static func frontWindowTitle(pid: pid_t) -> String? {
        let appEl = AXUIElementCreateApplication(pid)
        var win: AnyObject?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &win) == .success,
              let window = win else { return nil }
        var title: AnyObject?
        // Safe to force-cast: AX calls return AXUIElement if win is non-nil
        let axWin = window as! AXUIElement
        guard AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }

    private static func chromeActiveTab() -> (String?, String?) {
        let src = """
        tell application "Google Chrome"
            if (count of windows) = 0 then return ""
            set t to title of active tab of front window
            set u to URL of active tab of front window
            return t & "\\n" & u
        end tell
        """
        guard let script = NSAppleScript(source: src) else { return (nil, nil) }
        var err: NSDictionary?
        let out = script.executeAndReturnError(&err).stringValue ?? ""
        if err != nil { return (nil, nil) }
        let parts = out.components(separatedBy: "\n")
        let title = parts.first
        let url = parts.count > 1 ? parts[1] : nil
        return (title?.isEmpty == true ? nil : title, url?.isEmpty == true ? nil : url)
    }
}
