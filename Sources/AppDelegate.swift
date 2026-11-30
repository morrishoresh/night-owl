import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let monitor = SleepMonitor()
    private let keepAwake = KeepAwake()
    private let wakeTracker = WakeTracker()
    private let keptAwakeImage = OwlArt.menuBarImage(.keptAwake)
    private let keptAwakeWithDisplayImage = OwlArt.menuBarImage(.keptAwakeWithDisplay)
    private let awakeByOthersImage = OwlArt.menuBarImage(.awakeByOthers)
    private let canSleepImage = OwlArt.menuBarImage(.canSleep)
    private var expiryTimer: Timer?

    /// Duration presets in minutes; 0 means until turned off.
    private static let durationPresets = [0, 15, 30, 60, 120, 240, 480]

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        monitor.onChange = { [weak self] state in self?.updateIcon(state) }
        monitor.start()
        wakeTracker.start()
        updateIcon(monitor.state)

        // Run-loop timers do not advance while the Mac sleeps (e.g. lid closed), so the
        // deadline is also checked on wake.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.checkExpiry() }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        expiryTimer = timer
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.checkExpiry() }
    }

    private func checkExpiry() {
        guard keepAwake.expireIfDue() else { return }
        monitor.refresh()
        updateIcon(monitor.state)
    }

    func applicationWillTerminate(_ notification: Notification) {
        keepAwake.setOn(false)
    }

    private func updateIcon(_ state: SleepState) {
        guard let button = statusItem.button else { return }
        if keepAwake.keepsDisplayOn {
            button.image = keptAwakeWithDisplayImage
            button.toolTip = "NightOwl: keeping Mac and display awake" + untilSuffix()
        } else if keepAwake.isOn {
            button.image = keptAwakeImage
            button.toolTip = "NightOwl: keeping Mac awake" + untilSuffix()
        } else if state.isAwake {
            button.image = awakeByOthersImage
            button.toolTip = "NightOwl: off, but Mac is kept awake by another source"
        } else {
            button.image = canSleepImage
            button.toolTip = "NightOwl: Mac can sleep"
        }
    }

    private func untilSuffix() -> String {
        guard let endsAt = keepAwake.endsAt else { return "" }
        return " until " + endsAt.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        monitor.refresh()
        let state = monitor.state
        menu.removeAllItems()

        menu.addItem(disabled(state.isAwake ? "Awake: Mac won't idle-sleep" : "Mac can sleep normally"))
        menu.addItem(disabled(wakeTracker.menuTitle()))
        if let reason = wakeTracker.reasonTitle {
            menu.addItem(disabled(truncated(reason), indent: 1))
        }
        menu.addItem(.separator())

        let toggle = item("Keep Mac Awake", #selector(toggleKeepAwake))
        toggle.state = keepAwake.isOn ? .on : .off
        menu.addItem(toggle)

        let display = item("Keep Display On Too", #selector(toggleDisplay))
        display.state = keepAwake.keepsDisplayOn ? .on : .off
        display.isEnabled = keepAwake.isOn
        display.indentationLevel = 1
        menu.addItem(display)

        let duration = NSMenuItem(title: "Duration: \(Self.durationTitle(keepAwake.durationMinutes))",
                                  action: nil, keyEquivalent: "")
        duration.indentationLevel = 1
        duration.submenu = durationMenu()
        menu.addItem(duration)

        if let endsAt = keepAwake.endsAt {
            let left = max(0, Int(endsAt.timeIntervalSinceNow / 60))
            menu.addItem(disabled("Turns off at \(endsAt.formatted(date: .omitted, time: .shortened))"
                                  + " (\(Self.durationTitle(left, short: true)) left)", indent: 1))
        }

        if state.isAwake {
            menu.addItem(.separator())
            menu.addItem(disabled("Kept awake by:"))
            if state.sleepDisabledInSettings {
                menu.addItem(disabled("System Settings: never sleep on \(state.powerSource)", indent: 1))
            }
            for blocker in state.blockers {
                menu.addItem(blockerItem(blocker))
            }
        }

        menu.addItem(.separator())
        menu.addItem(item("Open Battery Settings…", #selector(openBatterySettings)))
        let login = item("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit NightOwl", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func durationMenu() -> NSMenu {
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        let current = keepAwake.durationMinutes
        for minutes in Self.durationPresets {
            let row = item(Self.durationTitle(minutes), #selector(chooseDuration(_:)))
            row.tag = minutes
            row.state = minutes == current ? .on : .off
            submenu.addItem(row)
            if minutes == 0 { submenu.addItem(.separator()) }
        }
        submenu.addItem(.separator())
        let isCustom = !Self.durationPresets.contains(current)
        let custom = item(isCustom ? "Custom (\(Self.durationTitle(current)))…" : "Custom…",
                          #selector(chooseCustomDuration))
        custom.state = isCustom ? .on : .off
        submenu.addItem(custom)
        return submenu
    }

    /// "Until Turned Off", "15 Minutes", "1 Hour", "1 Hour 30 Minutes"; short: "15m", "1h 30m".
    private static func durationTitle(_ minutes: Int, short: Bool = false) -> String {
        if minutes <= 0 { return short ? "<1m" : "Until Turned Off" }
        let hours = minutes / 60, rest = minutes % 60
        if short { return [hours > 0 ? "\(hours)h" : nil, rest > 0 || hours == 0 ? "\(rest)m" : nil]
            .compactMap { $0 }.joined(separator: " ") }
        func unit(_ n: Int, _ name: String) -> String { "\(n) \(name)\(n == 1 ? "" : "s")" }
        return [hours > 0 ? unit(hours, "Hour") : nil, rest > 0 ? unit(rest, "Minute") : nil]
            .compactMap { $0 }.joined(separator: " ")
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func disabled(_ title: String, indent: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.indentationLevel = indent
        return item
    }

    /// Process-backed blockers get a submenu (Activity Monitor, plus Quit / Force Quit when the
    /// process is the user's); the rest stay as plain rows.
    private func blockerItem(_ blocker: SleepBlocker) -> NSMenuItem {
        let title = "\(blocker.owner): \(truncated(blocker.detail))"
        guard let process = blocker.process else { return disabled(title, indent: 1) }
        let row = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        row.indentationLevel = 1
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        var actions = [item("Show in Activity Monitor", #selector(showInActivityMonitor(_:)))]
        if process.canQuit {
            actions.append(item("Quit \(process.name)", #selector(quitBlocker(_:))))
            actions.append(item("Force Quit \(process.name)", #selector(forceQuitBlocker(_:))))
        }
        for (index, action) in actions.enumerated() {
            if index == 1 { submenu.addItem(.separator()) }
            action.representedObject = process
            submenu.addItem(action)
        }
        row.submenu = submenu
        return row
    }

    private func truncated(_ text: String, limit: Int = 60) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }

    // MARK: - Actions

    @objc private func toggleKeepAwake() {
        keepAwake.setOn(!keepAwake.isOn)
        monitor.refresh()
        updateIcon(monitor.state)
    }

    @objc private func toggleDisplay() {
        keepAwake.setDisplayOn(!keepAwake.keepsDisplayOn)
        monitor.refresh()
        updateIcon(monitor.state)
    }

    @objc private func chooseDuration(_ sender: NSMenuItem) {
        keepAwake.durationMinutes = sender.tag
        updateIcon(monitor.state)
    }

    @objc private func chooseCustomDuration() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Keep Mac Awake for"
        alert.informativeText = "Minutes, or hours and minutes as h:mm (e.g. 90 or 1:30)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        let current = keepAwake.durationMinutes
        field.stringValue = current > 0 ? String(format: "%d:%02d", current / 60, current % 60) : ""
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let minutes = Self.parseMinutes(field.stringValue), (1...7 * 24 * 60).contains(minutes) else {
            let error = NSAlert()
            error.messageText = "Invalid duration"
            error.informativeText = "Enter minutes (90) or hours and minutes (1:30), up to 7 days."
            error.runModal()
            return
        }
        keepAwake.durationMinutes = minutes
        updateIcon(monitor.state)
    }

    /// "90" -> 90, "1:30" -> 90.
    private static func parseMinutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count {
        case 1: return Int(parts[0])
        case 2:
            guard let h = Int(parts[0]), let m = Int(parts[1]), h >= 0, (0..<60).contains(m) else { return nil }
            return h * 60 + m
        default: return nil
        }
    }

    @objc private func quitBlocker(_ sender: NSMenuItem) { endBlocker(sender, force: false) }
    @objc private func forceQuitBlocker(_ sender: NSMenuItem) { endBlocker(sender, force: true) }

    private func endBlocker(_ sender: NSMenuItem, force: Bool) {
        guard let target = sender.representedObject as? BlockerProcess, target.canQuit else { return }
        let verb = force ? "Force Quit" : "Quit"

        NSApp.activate(ignoringOtherApps: true)
        let confirm = NSAlert()
        confirm.messageText = "\(verb) \(target.name)?"
        confirm.informativeText = "Process \(target.processName) (pid \(target.pid)) is keeping the Mac awake."
            + (force ? " Unsaved work will be lost." : "")
        confirm.addButton(withTitle: verb)
        confirm.addButton(withTitle: "Cancel")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }

        // The pid may have exited and been reused while the alert was open.
        guard SleepMonitor.processName(target.pid) == target.processName else {
            monitor.refresh()
            return
        }

        if let app = NSRunningApplication(processIdentifier: target.pid) {
            _ = force ? app.forceTerminate() : app.terminate()
        } else if kill(target.pid, force ? SIGKILL : SIGTERM) != 0 {
            let alert = NSAlert()
            alert.messageText = "Could not \(verb.lowercased()) \(target.name)"
            alert.informativeText = String(cString: strerror(errno))
            alert.runModal()
        }
        monitor.refresh()
    }

    @objc private func showInActivityMonitor(_ sender: NSMenuItem) {
        guard let process = sender.representedObject as? BlockerProcess else { return }
        ActivityMonitor.show(process.searchName)
    }

    @objc private func openBatterySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!
        if !NSWorkspace.shared.open(url) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Could not change Launch at Login"
            alert.runModal()
        }
    }
}
