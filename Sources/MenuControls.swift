import AppKit

// Control Center style controls hosted in menu item views. Clicking them does not close the menu.

/// Shared layout of the menu's custom views.
enum MenuLayout {
    static let width: CGFloat = 330
    /// Horizontal margin of cards and rows inside the menu, matching the status card.
    static let inset: CGFloat = 6
    static let padding: CGFloat = 10

    /// A menu item hosting `view`; the view stretches to the menu's width.
    static func item(_ view: NSView) -> NSMenuItem {
        view.autoresizingMask = [.width]
        let item = NSMenuItem()
        item.view = view
        return item
    }
}

/// A custom-drawn clickable control: tracks hover and press, and calls `onClick` on release inside.
class MenuButton: NSView {
    var onClick: (() -> Void)?
    var isEnabled = true {
        didSet { alphaValue = isEnabled ? 1 : 0.45; needsDisplay = true }
    }
    private(set) var isHovered = false
    private(set) var isPressed = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let fire = isPressed && bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if fire { onClick?() }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onClick?()
        return true
    }

    /// Translucent fill that reads on both light and dark menus.
    static func fill(_ alpha: CGFloat) -> NSColor { NSColor.labelColor.withAlphaComponent(alpha) }

    static func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }

    static func drawCentered(_ image: NSImage, in rect: NSRect) {
        let size = image.size
        image.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                              width: size.width, height: size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    static func draw(_ text: String, font: NSFont, color: NSColor, in rect: NSRect,
                     alignment: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = alignment
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color,
                                                                   .paragraphStyle: style])
        let height = string.boundingRect(with: rect.size, options: .usesLineFragmentOrigin).height
        string.draw(with: NSRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        ceil(NSAttributedString(string: text, attributes: [.font: font]).size().width)
    }
}

/// A switch row: round icon button (filled in `color` when on), title and status line.
final class ToggleRow: MenuButton {
    static let height: CGFloat = 42

    let symbol: String
    let color: NSColor
    let title: String
    var subtitle: String
    var isOn: Bool

    init(symbol: String, color: NSColor, title: String, subtitle: String, isOn: Bool) {
        self.symbol = symbol
        self.color = color
        self.title = title
        self.subtitle = subtitle
        self.isOn = isOn
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: Self.height))
        setAccessibilityLabel(title)
        setAccessibilityValue(isOn ? "on" : "off")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered && isEnabled {
            Self.fill(0.07).set()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        }
        let circle = NSRect(x: 6, y: (bounds.height - 30) / 2, width: 30, height: 30)
        let path = NSBezierPath(ovalIn: circle)
        if isOn {
            NSGradient(starting: color.highlight(withLevel: 0.2) ?? color, ending: color)?.draw(in: path, angle: 90)
        } else {
            Self.fill(0.12).set()
            path.fill()
        }
        if isPressed {
            NSColor(white: 0, alpha: 0.18).set()
            path.fill()
        }
        if let glyph = Self.symbol(symbol, size: 13, color: isOn ? .white : .labelColor) {
            Self.drawCentered(glyph, in: circle)
        }
        let x = circle.maxX + 10
        let width = bounds.width - x - 6
        Self.draw(title, font: .systemFont(ofSize: 13, weight: .semibold), color: .labelColor,
                  in: NSRect(x: x, y: bounds.midY - 16, width: width, height: 16))
        Self.draw(subtitle, font: .systemFont(ofSize: 11), color: .secondaryLabelColor,
                  in: NSRect(x: x, y: bounds.midY + 1, width: width, height: 14))
    }
}

/// A capsule chip, filled in `color` when selected.
final class Chip: MenuButton {
    static let height: CGFloat = 22
    static let font = NSFont.systemFont(ofSize: 11, weight: .medium)
    static let selectedFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

    let title: String
    let color: NSColor
    let isSelected: Bool

    init(title: String, color: NSColor, isSelected: Bool, accessibilityLabel: String) {
        self.title = title
        self.color = color
        self.isSelected = isSelected
        super.init(frame: NSRect(x: 0, y: 0, width: 40, height: Self.height))
        setAccessibilityLabel(accessibilityLabel)
        setAccessibilitySelected(isSelected)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var naturalWidth: CGFloat { Self.textWidth(title, font: Self.selectedFont) + 16 }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if isSelected {
            NSGradient(starting: color.highlight(withLevel: 0.2) ?? color, ending: color)?.draw(in: path, angle: 90)
        } else {
            Self.fill(isHovered ? 0.15 : 0.08).set()
            path.fill()
        }
        if isPressed {
            NSColor(white: 0, alpha: 0.15).set()
            path.fill()
        }
        Self.draw(title, font: isSelected ? Self.selectedFont : Self.font,
                  color: isSelected ? .white : .labelColor, in: bounds, alignment: .center)
    }
}

/// A capsule button with an optional SF Symbol, for actions that leave the menu.
final class PillButton: MenuButton {
    static let height: CGFloat = 24
    static let font = NSFont.systemFont(ofSize: 12, weight: .medium)

    let title: String
    let symbol: String?

    init(title: String, symbol: String?) {
        self.title = title
        self.symbol = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: 80, height: Self.height))
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var naturalWidth: CGFloat { Self.textWidth(title, font: Self.font) + (symbol == nil ? 22 : 40) }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        Self.fill(isPressed ? 0.2 : isHovered ? 0.14 : 0.08).set()
        path.fill()
        var textRect = bounds.insetBy(dx: 11, dy: 0)
        if let symbol, let glyph = Self.symbol(symbol, size: 11, color: .labelColor) {
            Self.drawCentered(glyph, in: NSRect(x: 9, y: 0, width: 16, height: bounds.height))
            textRect = NSRect(x: 29, y: 0, width: bounds.width - 29 - 11, height: bounds.height)
        }
        Self.draw(title, font: Self.font, color: .labelColor, in: textRect)
    }
}

/// A small switch with its label on the right.
final class SwitchButton: MenuButton {
    static let height: CGFloat = 24
    static let font = NSFont.systemFont(ofSize: 12)

    let title: String
    let isOn: Bool

    init(title: String, isOn: Bool) {
        self.title = title
        self.isOn = isOn
        super.init(frame: NSRect(x: 0, y: 0, width: 120, height: Self.height))
        setAccessibilityLabel(title)
        setAccessibilityValue(isOn ? "on" : "off")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }

    var naturalWidth: CGFloat { 26 + 8 + Self.textWidth(title, font: Self.font) }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: 0, y: (bounds.height - 15) / 2, width: 26, height: 15)
        let trackPath = NSBezierPath(roundedRect: track, xRadius: 7.5, yRadius: 7.5)
        (isOn ? NSColor.controlAccentColor : Self.fill(isHovered ? 0.22 : 0.15)).set()
        trackPath.fill()
        let knobX = isOn ? track.maxX - 13.5 : track.minX + 1.5
        let knob = NSBezierPath(ovalIn: NSRect(x: knobX, y: track.minY + 1.5, width: 12, height: 12))
        NSShadow.withShadow { NSColor.white.set(); knob.fill() }
        Self.draw(title, font: Self.font, color: .labelColor,
                  in: NSRect(x: track.maxX + 8, y: 0, width: bounds.width - track.maxX - 8, height: bounds.height))
    }
}

private extension NSShadow {
    static func withShadow(_ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.3)
        shadow.shadowBlurRadius = 1.5
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.set()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// The card holding the Keep Mac Awake and Keep Display On Too rows and the duration chips.
final class ControlsCard: NSView {
    struct DurationChoice {
        let title: String
        let accessibilityLabel: String
        let isSelected: Bool
        let action: () -> Void
    }

    private let rows: [ToggleRow]
    private let chips: [Chip]
    private static let labelHeight: CGFloat = 16
    /// Small, so the card sits close under the status card.
    private static let topMargin: CGFloat = 2

    init(rows: [ToggleRow], durations: [DurationChoice]) {
        self.rows = rows
        chips = durations.map { choice in
            let chip = Chip(title: choice.title, color: .systemOrange, isSelected: choice.isSelected,
                            accessibilityLabel: choice.accessibilityLabel)
            chip.onClick = choice.action
            return chip
        }
        let content = 6 + CGFloat(rows.count) * ToggleRow.height + 4 + 5 + Self.labelHeight + 4 + Chip.height
            + MenuLayout.padding
        let height = Self.topMargin + content + MenuLayout.inset
        super.init(frame: NSRect(x: 0, y: 0, width: MenuLayout.width, height: height))
        (rows as [NSView] + chips).forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    private var card: NSRect {
        NSRect(x: MenuLayout.inset, y: Self.topMargin, width: bounds.width - 2 * MenuLayout.inset,
               height: bounds.height - Self.topMargin - MenuLayout.inset)
    }

    private var dividerY: CGFloat { card.minY + 6 + CGFloat(rows.count) * ToggleRow.height + 4 }

    override func layout() {
        super.layout()
        var y = card.minY + 6
        for row in rows {
            row.frame = NSRect(x: card.minX + 4, y: y, width: card.width - 8, height: ToggleRow.height)
            y += ToggleRow.height
        }
        // Chips share the row's width in proportion to their text.
        let chipsY = dividerY + 5 + Self.labelHeight + 4
        let left = card.minX + MenuLayout.padding
        let available = card.width - 2 * MenuLayout.padding - CGFloat(max(0, chips.count - 1)) * 4
        let natural = chips.reduce(0) { $0 + $1.naturalWidth }
        let extra = max(0, available - natural) / CGFloat(max(1, chips.count))
        var x = left
        for chip in chips {
            let width = natural > available ? chip.naturalWidth * available / natural : chip.naturalWidth + extra
            chip.frame = NSRect(x: x, y: chipsY, width: width, height: Chip.height)
            x += width + 4
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        MenuButton.fill(0.05).set()
        NSBezierPath(roundedRect: card, xRadius: 12, yRadius: 12).fill()
        MenuButton.fill(0.1).set()
        NSRect(x: card.minX + MenuLayout.padding, y: dividerY, width: card.width - 2 * MenuLayout.padding,
               height: 1).fill()
        MenuButton.draw("Duration", font: .systemFont(ofSize: 11, weight: .medium), color: .secondaryLabelColor,
                        in: NSRect(x: card.minX + MenuLayout.padding, y: dividerY + 5,
                                   width: card.width - 2 * MenuLayout.padding, height: Self.labelHeight))
    }
}

/// Small secondary section title, e.g. "Kept awake by".
final class SectionLabel: NSView {
    private let title: String

    init(_ title: String) {
        self.title = title
        super.init(frame: NSRect(x: 0, y: 0, width: MenuLayout.width, height: 22))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        MenuButton.draw(title, font: .systemFont(ofSize: 11, weight: .semibold), color: .secondaryLabelColor,
                        in: NSRect(x: MenuLayout.inset + MenuLayout.padding, y: 4,
                                   width: bounds.width - 2 * (MenuLayout.inset + MenuLayout.padding),
                                   height: bounds.height - 4))
    }
}

/// Bottom row: a switch on the left, buttons on the right.
final class FooterRow: NSView {
    private let toggle: SwitchButton
    private let buttons: [PillButton]

    init(toggle: SwitchButton, buttons: [PillButton]) {
        self.toggle = toggle
        self.buttons = buttons
        super.init(frame: NSRect(x: 0, y: 0, width: MenuLayout.width, height: PillButton.height + 12))
        ([toggle] as [NSView] + buttons).forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let left = MenuLayout.inset + MenuLayout.padding
        toggle.frame = NSRect(x: left, y: 6, width: toggle.naturalWidth, height: SwitchButton.height)
        var x = bounds.width - MenuLayout.inset - 4
        for button in buttons.reversed() {
            x -= button.naturalWidth
            button.frame = NSRect(x: x, y: 6, width: button.naturalWidth, height: PillButton.height)
            x -= 6
        }
    }
}

/// A small round icon button, e.g. the actions on a blocker row.
final class IconButton: MenuButton {
    static let side: CGFloat = 22

    let symbol: String
    let tint: NSColor

    init(symbol: String, tint: NSColor = .labelColor, label: String) {
        self.symbol = symbol
        self.tint = tint
        super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        toolTip = label
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        Self.fill(isPressed ? 0.22 : isHovered ? 0.15 : 0.07).set()
        NSBezierPath(ovalIn: bounds).fill()
        if let glyph = Self.symbol(symbol, size: 10, color: tint) { Self.drawCentered(glyph, in: bounds) }
    }
}

/// One source keeping the Mac awake: its icon, name and reason, and action buttons on the right.
final class BlockerRow: NSView {
    static let height: CGFloat = 30

    private let icon: NSImage
    private let title: String
    private let detail: String
    private let buttons: [IconButton]

    init(icon: NSImage, title: String, detail: String, buttons: [IconButton]) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.buttons = buttons
        super.init(frame: NSRect(x: 0, y: 0, width: MenuLayout.width, height: Self.height))
        buttons.forEach(addSubview)
        toolTip = "\(title): \(detail)"
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("\(title): \(detail)")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    private var buttonsMinX: CGFloat {
        bounds.width - MenuLayout.inset - MenuLayout.padding
            - CGFloat(buttons.count) * (IconButton.side + 4) + 4
    }

    override func layout() {
        super.layout()
        var x = buttonsMinX
        for button in buttons {
            button.frame = NSRect(x: x, y: (bounds.height - IconButton.side) / 2,
                                  width: IconButton.side, height: IconButton.side)
            x += IconButton.side + 4
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let left = MenuLayout.inset + MenuLayout.padding
        icon.draw(in: NSRect(x: left, y: (bounds.height - 20) / 2, width: 20, height: 20),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let x = left + 28
        let width = (buttons.isEmpty ? bounds.width - MenuLayout.inset - MenuLayout.padding : buttonsMinX - 8) - x
        let titleFont = NSFont.systemFont(ofSize: 13, weight: .medium)
        let titleWidth = min(width, MenuButton.textWidth(title, font: titleFont) + 2)
        MenuButton.draw(title, font: titleFont, color: .labelColor,
                        in: NSRect(x: x, y: 0, width: titleWidth, height: bounds.height))
        let detailX = x + titleWidth + 6
        if detailX < x + width - 20 {
            MenuButton.draw(detail, font: .systemFont(ofSize: 12), color: .secondaryLabelColor,
                            in: NSRect(x: detailX, y: 0, width: x + width - detailX, height: bounds.height))
        }
    }
}
