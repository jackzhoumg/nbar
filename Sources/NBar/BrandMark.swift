import AppKit

/// NBar's mark: a pair of bull horns (牛) above a short vertical list (吧/bar).
///
/// The geometry is defined in a unit square with the origin at the bottom
/// left, so the same shape renders the menu bar glyph, the in-app logo and
/// the application icon.
enum BrandMark {
    /// Draws the mark filling `rect` with the current fill/stroke color.
    static func draw(in rect: CGRect, color: NSColor) {
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }

        color.setFill()

        // Horns: a tapered crescent, thick at the brow and pointed at the
        // tips, sweeping outward and up like a bull's horns.
        // Two separate horns with a small gap at the brow, so the shape
        // reads as horns rather than a crescent moon.
        for mirrored in [false, true] {
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { point(mirrored ? 1 - x : x, y) }
            let horn = NSBezierPath()
            horn.move(to: p(0.45, 0.50))
            horn.curve(to: p(0.03, 0.98), controlPoint1: p(0.16, 0.50), controlPoint2: p(0.02, 0.68))
            horn.curve(to: p(0.45, 0.69), controlPoint1: p(0.13, 0.79), controlPoint2: p(0.27, 0.69))
            horn.close()
            horn.fill()
        }

        // The list NBar collapses icons into: two equal bars.
        let barHeight = 0.13 * rect.height
        for (centerY, width) in [(0.30, 0.56), (0.08, 0.56)] as [(CGFloat, CGFloat)] {
            let bar = NSRect(
                x: rect.minX + (0.5 - width / 2) * rect.width,
                y: rect.minY + centerY * rect.height - barHeight / 2,
                width: width * rect.width,
                height: barHeight
            )
            NSBezierPath(roundedRect: bar, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
        }
    }

    /// A template image for the menu bar. macOS tints it for light and dark
    /// menu bars automatically.
    static func templateImage(pointSize: CGFloat = 16, canvas: NSSize? = nil) -> NSImage {
        let size = canvas ?? NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: size, flipped: false) { bounds in
            let markRect = CGRect(
                x: bounds.midX - pointSize / 2,
                y: bounds.midY - pointSize / 2,
                width: pointSize,
                height: pointSize
            )
            draw(in: markRect, color: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The full-color badge: the mark in white on NBar's gradient squircle.
    static func badgeImage(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { bounds in
            drawBadge(in: bounds)
            return true
        }
    }

    /// Draws the application icon artwork into `rect`.
    static func drawBadge(in rect: CGRect, includesShadow: Bool = false) {
        let radius = rect.width * 0.225
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        if includesShadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowBlurRadius = rect.width * 0.03
            shadow.shadowOffset = NSSize(width: 0, height: -rect.width * 0.012)
            shadow.set()
        }
        NSColor.black.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSGradient(colors: [Palette.gradientTop, Palette.gradientBottom])?.draw(in: rect, angle: -90)

        // A hairline highlight along the top edge, as on current macOS icons.
        NSColor.white.withAlphaComponent(0.18).setStroke()
        let rim = NSBezierPath(roundedRect: rect.insetBy(dx: rect.width * 0.004, dy: rect.width * 0.004), xRadius: radius, yRadius: radius)
        rim.lineWidth = rect.width * 0.008
        rim.stroke()
        NSGraphicsContext.restoreGraphicsState()

        let inset = rect.width * 0.22
        draw(in: rect.insetBy(dx: inset, dy: inset), color: .white)
    }
}

enum Palette {
    static let gradientTop = NSColor(srgbRed: 0.49, green: 0.43, blue: 1.00, alpha: 1)
    static let gradientBottom = NSColor(srgbRed: 0.20, green: 0.14, blue: 0.62, alpha: 1)
}
