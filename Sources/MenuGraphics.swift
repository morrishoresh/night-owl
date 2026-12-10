import AppKit

/// Menu item icons: a white SF Symbol on a colored rounded tile, as in System Settings.
enum MenuIcon {
    static let side: CGFloat = 16

    static func tile(_ symbol: String, _ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            NSGradient(starting: color.highlight(withLevel: 0.25) ?? color, ending: color)?.draw(in: path, angle: -90)
            let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) else { return true }
            let size = glyph.size
            glyph.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                  width: size.width, height: size.height))
            return true
        }
        return image
    }

    /// An app or file icon at menu size.
    static func sized(_ icon: NSImage) -> NSImage {
        let copy = icon.copy() as? NSImage ?? icon
        copy.size = NSSize(width: side, height: side)
        return copy
    }

    static func file(_ path: String) -> NSImage {
        sized(NSWorkspace.shared.icon(forFile: path))
    }

    static let brown = NSColor(srgbRed: 0.72, green: 0.42, blue: 0.17, alpha: 1)
    static let blue = NSColor(srgbRed: 0.20, green: 0.45, blue: 0.90, alpha: 1)
}

/// Status card at the top of the menu: the owl for the current mode on a night sky, the status,
/// the last wake, and the Keep Mac Awake countdown.
final class MenuHeaderView: NSView {
    struct Content {
        var mode: OwlArt.Mode
        var title: String
        var lines: [String]
        /// Fraction of the countdown still to run (0...1) and its caption; nil without a countdown.
        var countdown: (remaining: Double, caption: String)?
    }

    private static let width: CGFloat = 330
    private static let inset: CGFloat = 6
    private static let padding: CGFloat = 12
    private static let owlSide: CGFloat = 52
    private static let titleHeight: CGFloat = 18
    private static let lineHeight: CGFloat = 15
    private static let barHeight: CGFloat = 5

    private let content: Content

    init(_ content: Content) {
        self.content = content
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height(for: content)))
        autoresizingMask = [.width]
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(([content.title] + content.lines + [content.countdown?.caption].compactMap { $0 })
            .joined(separator: ". "))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    private static func textHeight(for content: Content) -> CGFloat {
        var height = titleHeight + CGFloat(content.lines.count) * lineHeight
        if content.countdown != nil { height += 7 + barHeight + 4 + lineHeight }
        return height
    }

    /// Always tall enough for a wake reason and a countdown, so turning Keep Mac Awake on or off
    /// does not move the controls below under the pointer.
    private static func height(for content: Content) -> CGFloat {
        var tallest = content
        tallest.lines = ["", ""]
        tallest.countdown = (0, "")
        return max(owlSide, textHeight(for: tallest)) + 2 * padding + 2 * inset
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        let cardPath = NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10)
        let (top, bottom) = skyColors
        NSGradient(starting: top, ending: bottom)?.draw(in: cardPath, angle: 90)

        NSGraphicsContext.saveGraphicsState()
        cardPath.addClip()
        drawSky(in: card)
        NSGraphicsContext.restoreGraphicsState()

        drawOwl(in: card)
        drawText(in: card)
    }

    /// Night sky in the awake modes; a dimmer slate sky when the Mac can sleep.
    private var skyColors: (NSColor, NSColor) {
        switch content.mode {
        case .keptAwake:
            return (NSColor(srgbRed: 0.30, green: 0.15, blue: 0.46, alpha: 1),
                    NSColor(srgbRed: 0.09, green: 0.10, blue: 0.30, alpha: 1))
        case .keptAwakeWithDisplay:
            return (NSColor(srgbRed: 0.13, green: 0.27, blue: 0.56, alpha: 1),
                    NSColor(srgbRed: 0.05, green: 0.10, blue: 0.30, alpha: 1))
        case .awakeByOthers:
            return (NSColor(srgbRed: 0.24, green: 0.25, blue: 0.38, alpha: 1),
                    NSColor(srgbRed: 0.10, green: 0.11, blue: 0.22, alpha: 1))
        case .canSleep:
            return (NSColor(srgbRed: 0.22, green: 0.23, blue: 0.27, alpha: 1),
                    NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 1))
        }
    }

    private func drawSky(in card: NSRect) {
        let starAlpha: CGFloat = content.mode == .canSleep ? 0.35 : 0.8
        NSColor(white: 1, alpha: starAlpha).set()
        // Kept in the strip under the moon, clear of the text.
        for (dx, dy, r) in [(-38.0, 8.0, 0.8), (-12, 38, 0.9), (-30, 46, 0.6), (-16, 62, 0.7),
                            (-34, 74, 0.8), (-14, 88, 0.6)] {
            let center = NSPoint(x: card.maxX + dx, y: card.minY + dy)
            NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)).fill()
        }

        // Crescent moon in the top-right corner: moon disc minus an offset disc.
        let moon = NSPoint(x: card.maxX - 20, y: card.minY + 19)
        let cut = NSBezierPath(rect: card)
        cut.append(NSBezierPath(ovalIn: NSRect(x: moon.x - 10, y: moon.y - 11, width: 15, height: 15)))
        cut.windingRule = .evenOdd
        NSGraphicsContext.saveGraphicsState()
        cut.addClip()
        NSColor(srgbRed: 1, green: 0.93, blue: 0.66, alpha: content.mode == .canSleep ? 0.45 : 1).set()
        NSBezierPath(ovalIn: NSRect(x: moon.x - 8, y: moon.y - 8, width: 16, height: 16)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawOwl(in card: NSRect) {
        let side = Self.owlSide
        let origin = NSPoint(x: card.minX + Self.padding, y: card.midY - side / 2)
        NSGraphicsContext.saveGraphicsState()
        // The owl is drawn bottom-up on its 18x18 grid; this view is flipped.
        let transform = NSAffineTransform()
        transform.translateX(by: origin.x, yBy: origin.y + side)
        transform.scaleX(by: side / 18, yBy: -side / 18)
        transform.concat()
        OwlArt.drawOwl(content.mode, outlineWidth: 0.5)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawText(in card: NSRect) {
        let x = card.minX + Self.padding + Self.owlSide + 12
        let width = card.maxX - Self.padding - 26 - x
        var y = card.midY - Self.textHeight(for: content) / 2

        draw(content.title, font: .systemFont(ofSize: 13, weight: .semibold), color: .white,
             in: NSRect(x: x, y: y, width: width, height: Self.titleHeight))
        y += Self.titleHeight
        for line in content.lines {
            draw(line, font: .systemFont(ofSize: 11), color: NSColor(white: 1, alpha: 0.72),
                 in: NSRect(x: x, y: y, width: width, height: Self.lineHeight))
            y += Self.lineHeight
        }

        guard let countdown = content.countdown else { return }
        y += 7
        let track = NSRect(x: x, y: y, width: width, height: Self.barHeight)
        NSColor(white: 1, alpha: 0.18).set()
        NSBezierPath(roundedRect: track, xRadius: Self.barHeight / 2, yRadius: Self.barHeight / 2).fill()
        let filled = NSRect(x: x, y: y, width: max(Self.barHeight, width * min(1, max(0, countdown.remaining))),
                            height: Self.barHeight)
        NSGradient(starting: NSColor(srgbRed: 1, green: 0.93, blue: 0.66, alpha: 1),
                   ending: NSColor(srgbRed: 0.98, green: 0.66, blue: 0.25, alpha: 1))?
            .draw(in: NSBezierPath(roundedRect: filled, xRadius: Self.barHeight / 2, yRadius: Self.barHeight / 2),
                  angle: 0)
        y += Self.barHeight + 4
        draw(countdown.caption, font: .monospacedDigitSystemFont(ofSize: 11, weight: .medium),
             color: NSColor(white: 1, alpha: 0.85), in: NSRect(x: x, y: y, width: width, height: Self.lineHeight))
    }

    private func draw(_ text: String, font: NSFont, color: NSColor, in rect: NSRect) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            .draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
