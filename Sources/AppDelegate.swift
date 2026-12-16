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
    private var headerTimer: Timer?
    private var headerItem: NSMenuItem?
    private var menuIsOpen = false

    /// Duration presets in minutes; 0 means until turned off.
    private static let durationPresets = [0, 15, 30, 60, 120, 240, 480]

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        monitor.onChange = { [weak self] state in
            self?.updateIcon(state)
            self?.rebuildOpenMenu()
        }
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

    private func mode(_ state: SleepState) -> OwlArt.Mode {
        if keepAwake.keepsDisplayOn { return .keptAwakeWithDisplay }
        if keepAwake.isOn { return .keptAwake }
        return state.isAwake ? .awakeByOthers : .canSleep
    }

    private func updateIcon(_ state: SleepState) {
        guard let button = statusItem.button else { return }
        switch mode(state) {
        case .keptAwakeWithDisplay:
            button.image = keptAwakeWithDisplayImage
            button.toolTip = "NightOwl: keeping Mac and display awake" + untilSuffix()
        case .keptAwake:
            button.image = keptAwakeImage
            button.toolTip = "NightOwl: keeping Mac awake" + untilSuffix()
        case .awakeByOthers:
            button.image = awakeByOthersImage
            button.toolTip = "NightOwl: off, but Mac is kept awake by another source"
        case .canSleep:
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
        buildMenu(menu)
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        // Keeps the countdown in the status card current while the menu stays open.
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in self?.updateHeader() }
        RunLoop.main.add(timer, forMode: .common)
        headerTimer = timer
    }

    /// Quitting while the menu is open can leave the auto-hidden Dock unable to slide in, so the menu closes first.
    @objc private func quitFromMenu() {
        statusItem.menu?.cancelTracking()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        headerTimer?.invalidate()
        headerTimer = nil
    }

    /// Rebuilds the open menu after a control in it changed something. Deferred, so the
    /// clicked control finishes handling its event before it is removed.
    private func rebuildOpenMenu() {
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            guard let self, self.menuIsOpen, let menu = self.statusItem.menu else { return }
            self.buildMenu(menu)
        }
    }

    private func buildMenu(_ menu: NSMenu) {
        let state = monitor.state
        menu.removeAllItems()

        let header = MenuLayout.item(headerView(state))
        headerItem = header
        menu.addItem(header)
        menu.addItem(MenuLayout.item(controlsCard()))

        if state.isAwake {
            menu.addItem(.separator())
            menu.addItem(MenuLayout.item(SectionLabel("Kept awake by")))
            if state.sleepDisabledInSettings {
                menu.addItem(MenuLayout.item(BlockerRow(
                    icon: MenuIcon.file("/System/Applications/System Settings.app"), title: "System Settings",
                    detail: "never sleep on \(state.powerSource)", buttons: [])))
            }
            for blocker in state.blockers {
                menu.addItem(blockerItem(blocker))
            }
        }

        menu.addItem(.separator())
        menu.addItem(MenuLayout.item(footerRow()))

        // Not shown; keeps ⌘Q working while the menu is open.
        let quit = NSMenuItem(title: "Quit NightOwl", action: #selector(quitFromMenu), keyEquivalent: "q")
        quit.target = self
        quit.isHidden = true
        quit.allowsKeyEquivalentWhenHidden = true
        menu.addItem(quit)
    }

    private func updateHeader() {
        headerItem?.view = headerView(monitor.state)
        headerItem?.view?.autoresizingMask = [.width]
    }

    private func headerView(_ state: SleepState) -> MenuHeaderView {
        let mode = mode(state)
        let title: String
        switch mode {
        case .keptAwakeWithDisplay: title = "Keeping Mac and display awake"
        case .keptAwake: title = "Keeping Mac awake"
        case .awakeByOthers: title = "Awake: Mac won't idle-sleep"
        case .canSleep: title = "Mac can sleep normally"
        }
        var lines = [wakeTracker.menuTitle()]
        if let reason = wakeTracker.reasonTitle { lines.append(reason) }

        var countdown: (remaining: Double, caption: String)?
        if let endsAt = keepAwake.endsAt {
            let left = max(0, endsAt.timeIntervalSinceNow)
            let total = TimeInterval(max(1, keepAwake.durationMinutes) * 60)
            countdown = (left / total, "Turns off at \(endsAt.formatted(date: .omitted, time: .shortened))"
                         + " · \(Self.durationTitle(Int(left / 60), short: true)) left")
        }
        return MenuHeaderView(.init(mode: mode, title: title, lines: lines, countdown: countdown))
    }

    private func controlsCard() -> ControlsCard {
        let awake = ToggleRow(symbol: "cup.and.saucer.fill", color: MenuIcon.brown, title: "Keep Mac Awake",
                              subtitle: keepAwake.isOn ? "On" + untilSuffix() : "Off", isOn: keepAwake.isOn)
        awake.onClick = { [weak self] in self?.toggleKeepAwake() }

        let display = ToggleRow(symbol: "display", color: MenuIcon.blue, title: "Keep Display On Too",
                                subtitle: keepAwake.keepsDisplayOn ? "On"
                                    : keepAwake.isOn ? "Off" : "Off · needs Keep Mac Awake",
                                isOn: keepAwake.keepsDisplayOn)
        display.isEnabled = keepAwake.isOn
        display.onClick = { [weak self] in self?.toggleDisplay() }

        let current = keepAwake.durationMinutes
        var durations = Self.durationPresets.map { minutes in
            ControlsCard.DurationChoice(
                title: minutes == 0 ? "∞" : Self.durationTitle(minutes, short: true),
                accessibilityLabel: Self.durationTitle(minutes), isSelected: minutes == current,
                action: { [weak self] in self?.chooseDuration(minutes) })
        }
        let isCustom = !Self.durationPresets.contains(current)
        durations.append(.init(title: isCustom ? Self.durationTitle(current, short: true) : "Custom…",
                               accessibilityLabel: "Custom duration", isSelected: isCustom,
                               action: { [weak self] in self?.chooseCustomDuration() }))
        return ControlsCard(rows: [awake, display], durations: durations)
    }

    private func footerRow() -> FooterRow {
        let login = SwitchButton(title: "Launch at Login", isOn: SMAppService.mainApp.status == .enabled)
        login.onClick = { [weak self] in self?.toggleLaunchAtLogin() }
        let battery = PillButton(title: "Battery…", symbol: "battery.100")
        battery.onClick = { [weak self] in self?.closeMenu { self?.openBatterySettings() } }
        let quit = PillButton(title: "Quit", symbol: "power")
        quit.onClick = { [weak self] in self?.quitFromMenu() }
        return FooterRow(toggle: login, buttons: [battery, quit])
    }

    /// Closes the menu, then runs `action` (e.g. one that shows an alert or another app).
    private func closeMenu(then action: @escaping () -> Void) {
        statusItem.menu?.cancelTracking()
        DispatchQueue.main.async(execute: action)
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

    /// Process-backed blockers get Show in Activity Monitor, plus Quit / Force Quit when the
    /// process is the user's; the rest have no actions.
    private func blockerItem(_ blocker: SleepBlocker) -> NSMenuItem {
        var buttons: [IconButton] = []
        if let process = blocker.process {
            let show = IconButton(symbol: "magnifyingglass", label: "Show in Activity Monitor")
            show.onClick = { [weak self] in self?.closeMenu { ActivityMonitor.show(process.searchName) } }
            buttons.append(show)
            if process.canQuit {
                let quit = IconButton(symbol: "xmark", label: "Quit \(process.name)")
                quit.onClick = { [weak self] in self?.closeMenu { self?.endBlocker(process, force: false) } }
                let force = IconButton(symbol: "bolt.fill", tint: .systemRed, label: "Force Quit \(process.name)")
                force.onClick = { [weak self] in self?.closeMenu { self?.endBlocker(process, force: true) } }
                buttons += [quit, force]
            }
        }
        return MenuLayout.item(BlockerRow(icon: blockerIcon(blocker), title: blocker.owner,
                                          detail: blocker.detail, buttons: buttons))
    }

    /// The owner's app icon; a Terminal tile for command-line processes, a gear tile for system ones.
    private func blockerIcon(_ blocker: SleepBlocker) -> NSImage {
        guard let pid = blocker.iconPID else { return keptAwakeImage }
        if let icon = NSRunningApplication(processIdentifier: pid)?.icon { return MenuIcon.sized(icon) }
        return blocker.process?.canQuit == true
            ? MenuIcon.tile("terminal.fill", .darkGray)
            : MenuIcon.tile("gearshape.2.fill", .systemGray)
    }

    // MARK: - Actions

    private func toggleKeepAwake() {
        keepAwake.setOn(!keepAwake.isOn)
        changed()
    }

    private func toggleDisplay() {
        keepAwake.setDisplayOn(!keepAwake.keepsDisplayOn)
        changed()
    }

    private func chooseDuration(_ minutes: Int) {
        keepAwake.durationMinutes = minutes
        changed()
    }

    /// Refreshes the menu bar icon and the open menu after a control changed something.
    private func changed() {
        monitor.refresh()
        updateIcon(monitor.state)
        rebuildOpenMenu()
    }

    private func chooseCustomDuration() {
        closeMenu { [weak self] in self?.askCustomDuration() }
    }

    private func askCustomDuration() {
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

    private func endBlocker(_ target: BlockerProcess, force: Bool) {
        guard target.canQuit else { return }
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

    private func openBatterySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!
        if !NSWorkspace.shared.open(url) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }

    private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            rebuildOpenMenu()
        } catch {
            closeMenu {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert(error: error)
                alert.messageText = "Could not change Launch at Login"
                alert.runModal()
            }
        }
    }
}
