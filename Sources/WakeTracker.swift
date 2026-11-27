import AppKit

/// Remembers when the Mac last fully woke from sleep (dark/maintenance wakes are not counted).
final class WakeTracker {
    private(set) var lastWake: Date?
    /// What woke the Mac, as `pmset -g log` reports it after "due to".
    private(set) var reason: String?
    private var logRead = false

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.lastWake = Date()
            self.reason = nil
            // powerd writes the wake's log entry shortly after the notification.
            self.readLog(after: 5)
        }

        // Wakes before NightOwl launched are only in the power management log, which takes
        // a couple of seconds to read.
        readLog(after: 0)
    }

    private func readLog(after delay: TimeInterval) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
            let logged = Self.lastWakeFromLog()
            DispatchQueue.main.async {
                guard let self else { return }
                self.logRead = true
                guard let logged else { return }
                // Skip a log entry older than the wake NightOwl saw itself.
                if let lastWake = self.lastWake, logged.date < lastWake.addingTimeInterval(-60) { return }
                self.lastWake = logged.date
                self.reason = logged.reason
            }
        }
    }

    /// Last "Wake" entry (full wake, unlike "DarkWake") in `pmset -g log`, if since boot.
    private static func lastWakeFromLog() -> (date: Date, reason: String?)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "log"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        // Lines look like
        // "2026-11-27 11:42:06 +0100 Wake   \tDarkWake to FullWake ... : due to HID Activity Using AC (...)".
        for line in text.split(separator: "\n").reversed() {
            let fields = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard fields.count >= 4, fields[3] == "Wake" || fields[3].hasPrefix("Wake\t"),
                  let date = formatter.date(from: fields[0...2].joined(separator: " "))
            else { continue }
            return date > bootTime() ? (date, reason(in: String(line))) : nil
        }
        return nil
    }

    private static func reason(in line: String) -> String? {
        guard let start = line.range(of: ": due to ")?.upperBound else { return nil }
        var text = line[start...]
        if let end = text.range(of: #" Using (AC|BATT)"#, options: .regularExpression) {
            text = text[..<end.lowerBound]
        }
        let reason = text.trimmingCharacters(in: .whitespaces)
        return reason.isEmpty ? nil : reason
    }

    private static func bootTime() -> Date {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return .distantPast }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }

    /// "Last woke: today 11:42 (2h 5m ago)"
    func menuTitle(now: Date = Date()) -> String {
        guard let lastWake else { return logRead ? "Last woke: not since startup" : "Last woke: checking…" }
        let time = DateFormatter()
        time.doesRelativeDateFormatting = true
        time.dateStyle = .short
        time.timeStyle = .short
        let ago = DateComponentsFormatter()
        ago.allowedUnits = [.day, .hour, .minute]
        ago.unitsStyle = .abbreviated
        ago.maximumUnitCount = 2
        let elapsed = now.timeIntervalSince(lastWake) < 60 ? "just now"
            : (ago.string(from: lastWake, to: now).map { "\($0) ago" } ?? "")
        return "Last woke: \(time.string(from: lastWake).lowercased()) (\(elapsed))"
    }

    /// "Woken by: keyboard or trackpad", or nil while the reason is unknown.
    var reasonTitle: String? {
        reason.map { "Woken by: \(Self.describe($0))" }
    }

    /// Plain names for the common `pmset` wake reasons; anything else is shown as logged.
    static func describe(_ reason: String) -> String {
        let lower = reason.lowercased()
        if lower.contains("hid activity") {
            return lower.contains("bluetooth") ? "Bluetooth keyboard or mouse" : "keyboard or trackpad"
        }
        if lower.contains("lid") { return "lid opened" }
        if lower.contains("powerbutton") || lower.contains("pwrbtn") { return "power button" }
        if lower == "useractivity assertion" { return "an app (UserActivity assertion)" }
        if lower == "notification" { return "notification" }
        return reason
    }
}
