import AppKit

/// Draws NBar's mark over MenuBarAgent's « overflow button.
///
/// NBar collapses items by letting macOS move them into its overflow, and
/// macOS shows « whenever an overflow exists. The shield replaces that glyph
/// with NBar's mark, so the spot reads as NBar's entry point. Clicks are
/// handled by `OverflowClickInterceptor`; the shield only handles them itself
/// when the interceptor is unavailable.
@MainActor
final class OverflowShield {
    var onClick: (() -> Void)?
    var onRightClick: (() -> Void)?

    private let panel: NSPanel
    private let shieldView: ShieldView

    /// - Parameter showsBackground: Draws a glass capsule behind the mark,
    ///   which hides « underneath. Without it only the mark is drawn.
    init(showsBackground: Bool = true) {
        shieldView = ShieldView(showsBackground: showsBackground)
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 32, height: 24),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        // The menu bar is window layer 24; `.statusBar` is 25.
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // No `.fullScreenAuxiliary`: full-screen spaces hide the menu bar,
        // so the shield must not appear there either.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = shieldView

        shieldView.onClick = { [weak self] in self?.onClick?() }
        shieldView.onRightClick = { [weak self] in self?.onRightClick?() }
    }

    var isVisible: Bool { panel.isVisible }

    /// The shield's frame in Cocoa screen coordinates, while it is shown.
    var visibleFrame: CGRect? { panel.isVisible ? panel.frame : nil }

    /// Lets clicks fall through to the screen below, where the event tap
    /// handles them.
    var passesClicksThrough: Bool {
        get { panel.ignoresMouseEvents }
        set { panel.ignoresMouseEvents = newValue }
    }

    /// Shows the shield centered on the overflow button.
    /// - Parameter buttonFrame: The button's frame in Cocoa screen coordinates.
    func show(over buttonFrame: CGRect) {
        let size = NSSize(width: max(32, buttonFrame.width + 14), height: 24)
        let frame = NSRect(
            x: (buttonFrame.midX - size.width / 2).rounded(),
            y: (buttonFrame.midY - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    /// Shows the shield filling `frame` (Cocoa screen coordinates), as a
    /// capsule with the mark and an optional count.
    func show(filling frame: CGRect, badge: String?) {
        let target = NSRect(
            x: frame.minX.rounded(),
            y: (frame.midY - 12).rounded(),
            width: max(32, frame.width.rounded()),
            height: 24
        )
        shieldView.badge = badge
        if panel.frame != target {
            panel.setFrame(target, display: true)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        if panel.isVisible { panel.orderOut(nil) }
    }

    func setHighlighted(_ highlighted: Bool) {
        shieldView.isActive = highlighted
    }
}

private final class ShieldView: NSView {
    var onClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var isActive = false { didSet { markView.isActive = isActive } }
    var badge: String? {
        get { markView.badge }
        set { markView.badge = newValue }
    }

    private let background: NSView
    private let markView = MarkView()

    init(showsBackground: Bool) {
        // A Liquid Glass capsule matches the way macOS 26+ highlights menu
        // bar items. Older systems get the menu material.
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = 12
            background = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .menu
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 12
            effect.layer?.cornerCurve = .continuous
            effect.layer?.masksToBounds = true
            background = effect
        }
        super.init(frame: .zero)
        background.isHidden = !showsBackground

        background.autoresizingMask = [.width, .height]
        markView.autoresizingMask = [.width, .height]
        // The mark must be a sibling above the background: a view's own
        // drawing is covered by its subviews.
        addSubview(background)
        addSubview(markView)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("NBar")
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        background.frame = bounds
        markView.frame = bounds
    }

    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { onRightClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class MarkView: NSView {
    var isActive = false { didSet { needsDisplay = true } }
    /// Text after the mark, such as the number of collapsed icons.
    var badge: String? { didSet { if badge != oldValue { needsDisplay = true } } }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        if isActive {
            NSColor.labelColor.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 11, yRadius: 11).fill()
        }
        let markSize: CGFloat = 15
        let text = badge.map {
            NSAttributedString(string: $0, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ])
        }
        let gap: CGFloat = 5
        let textWidth = text.map { ceil($0.size().width) } ?? 0
        let contentWidth = markSize + (text == nil ? 0 : gap + textWidth)
        // Center the mark and count; drop the count when it does not fit.
        let showsText = text != nil && contentWidth + 12 <= bounds.width
        let width = showsText ? contentWidth : markSize
        let originX = (bounds.midX - width / 2).rounded()
        BrandMark.draw(
            in: NSRect(x: originX, y: bounds.midY - markSize / 2, width: markSize, height: markSize),
            color: .labelColor
        )
        if showsText, let text {
            let size = text.size()
            text.draw(at: NSPoint(x: originX + markSize + gap, y: (bounds.midY - size.height / 2).rounded()))
        }
    }
}
