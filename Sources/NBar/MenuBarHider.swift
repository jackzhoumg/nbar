import AppKit
import OSLog

/// Collapses the status items to the left of NBar's own item.
///
/// macOS 27 draws every status item in MenuBarAgent and moves items that do
/// not fit into its own overflow (the « button). NBar widens its own item to
/// fill the space between the notch and NBar, so every item to its left
/// overflows. The collapsed items stay reachable through Accessibility from
/// NBar's panel. NBar draws its mark over « and intercepts clicks on it, so a
/// click opens NBar instead of spreading the collapsed items. No private API
/// is used.
///
/// Two macOS 27 behaviors shape this design:
/// - Items from one app overflow as a group, so NBar must own exactly one
///   status item. A separate spacer item would drag NBar into the overflow.
/// - If the widened item does not fit, MenuBarAgent overflows it or draws «
///   on top of it. NBar then steps the width down until it fits, and never
///   grows past a width that did not fit.
@MainActor
final class MenuBarHider {
    /// Room left of NBar for MenuBarAgent's overflow button and its padding.
    nonisolated static let overflowMargin: CGFloat = 48
    /// MenuBarAgent draws an item this much wider than its length.
    nonisolated static let itemPadding: CGFloat = 16
    /// Below this width there is nothing worth hiding.
    nonisolated static let minimumConcealingLength: CGFloat = 60
    /// How much to shrink when the widened item did not fit.
    nonisolated static let shrinkStep: CGFloat = 24
    /// Ignore width changes smaller than this, to avoid needless reflows.
    nonisolated static let growthThreshold: CGFloat = 12

    /// Returns the item length that fills the menu bar from `boundaryX` to
    /// the item's right edge, or nil when there is no room to hide anything.
    nonisolated static func concealingLength(itemMaxX: CGFloat, boundaryX: CGFloat) -> CGFloat? {
        let length = (itemMaxX - boundaryX - overflowMargin - itemPadding).rounded(.down)
        return length >= minimumConcealingLength ? length : nil
    }

    /// Converts between AX/CoreGraphics frames (origin at the top left of the
    /// primary display) and Cocoa frames (origin at the bottom left). The
    /// conversion is its own inverse.
    nonisolated static func cocoaFrame(fromAX frame: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: frame.minX,
            y: primaryScreenHeight - frame.maxY,
            width: frame.width,
            height: frame.height
        )
    }

    enum State: Equatable {
        case disabled
        /// macOS before 27 has no system overflow to collapse items into.
        case unsupported
        case concealing
        /// NBar's item is not drawn in the visible bar, so it cannot be sized.
        case needsPlacement
        /// NBar sits too close to the notch to have anything on its left.
        case nothingToHide
    }

    var onStateChange: ((State) -> Void)?
    var onActivate: (() -> Void)?
    var onContextMenu: (() -> Void)?

    private let statusItem: NSStatusItem
    private let accessibility: AccessibilityService
    private let shield = OverflowShield()
    private let interceptor = OverflowClickInterceptor()
    private let queue = DispatchQueue(label: "io.github.jackzhoumg.nbar.menu-bar-geometry", qos: .utility)
    private var timer: Timer?
    private var isMeasuring = false

    /// Length currently in use, nil while NBar is at its normal size.
    private var attemptedLength: CGFloat?
    /// The last length at which NBar was drawn.
    private var lastGoodLength: CGFloat?
    /// A larger length seen in one read, applied only if the next agrees.
    private var pendingGrowth: CGFloat?
    /// Consecutive reads in which the widened item did not fit.
    private var missedReads = 0
    /// The left edge of NBar's right neighbor in the last read.
    private var lastRightEdge: CGFloat?
    /// The largest length known to fit for a given right edge.
    private var ceiling: (rightEdge: CGFloat, length: CGFloat)?
    private let log = Logger(subsystem: "io.github.jackzhoumg.nbar", category: "MenuBarHider")
    private var markVisibleInItem = true

    /// The latest « frame (AX coordinates) and whether it is spread out.
    private var overflowFrame: CGRect?
    private var overflowIsExpanded = false

    private(set) var state: State = .disabled {
        didSet {
            guard state != oldValue else { return }
            log.notice("State \(String(describing: oldValue), privacy: .public) → \(String(describing: self.state), privacy: .public)")
            onStateChange?(state)
        }
    }

    var isSupported: Bool {
        if #available(macOS 27.0, *) { return true }
        return false
    }

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "hideOriginalItems") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "hideOriginalItems")
            reset()
        }
    }

    init(statusItem: NSStatusItem, accessibility: AccessibilityService) {
        self.statusItem = statusItem
        self.accessibility = accessibility

        shield.onClick = { [weak self] in self?.onActivate?() }
        shield.onRightClick = { [weak self] in self?.onContextMenu?() }
        interceptor.shouldIntercept = { [weak self] point in self?.shouldIntercept(point) ?? false }
        interceptor.onClick = { [weak self] isRight in
            isRight ? self?.onContextMenu?() : self?.onActivate?()
        }
        applyLength(nil, showsMark: true)
    }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
        update()
    }

    /// Returns NBar to its normal size and measures again from scratch.
    /// Used when the screen changes or the feature is toggled.
    func reset() {
        attemptedLength = nil
        lastGoodLength = nil
        pendingGrowth = nil
        missedReads = 0
        ceiling = nil
        lastRightEdge = nil
        shield.hide()
        applyLength(nil, showsMark: true)
        update()
    }

    func setPanelOpen(_ open: Bool) {
        shield.setHighlighted(open)
    }

    func update() {
        guard isSupported else {
            state = .unsupported
            return
        }
        guard isEnabled, accessibility.isTrusted, let screen = NSScreen.screens.first else {
            attemptedLength = nil
            shield.hide()
            applyLength(nil, showsMark: true)
            state = .disabled
            return
        }
        if !interceptor.isRunning {
            if interceptor.start() {
                log.notice("Click interceptor for « is running")
                shield.passesClicksThrough = true
            } else {
                log.error("Click interceptor for « could not start; the shield handles clicks")
            }
        }
        guard !isMeasuring else { return }
        isMeasuring = true

        // On a notched display, status items live right of the notch.
        // Without a notch, keep the left half for the app's own menus.
        let boundaryX = screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX
        let regionWidth = screen.frame.maxX - boundaryX
        let screenHeight = screen.frame.height
        let screenMaxX = screen.frame.maxX
        let pid = ProcessInfo.processInfo.processIdentifier
        let service = accessibility

        queue.async { [weak self] in
            let geometry = service.menuBarGeometry(ownedBy: pid, minimumX: boundaryX, maximumX: screenMaxX)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isMeasuring = false
                self.apply(geometry, boundaryX: boundaryX, regionWidth: regionWidth, screenHeight: screenHeight)
            }
        }
    }

    // MARK: Sizing

    /// The width NBar should have, measured to the item on its right.
    ///
    /// The limit comes from the right neighbor, not NBar's own right edge:
    /// NBar's edge can move as NBar grows, and measuring from it made NBar
    /// grow without end until macOS discarded it. The result is also capped
    /// at the width of the region right of the notch, since macOS 27 drops
    /// any status item wider than that.
    nonisolated static func targetLength(rightEdgeX: CGFloat, boundaryX: CGFloat, regionWidth: CGFloat) -> CGFloat? {
        guard let length = concealingLength(itemMaxX: rightEdgeX, boundaryX: boundaryX) else { return nil }
        return min(length, maximumLength(regionWidth: regionWidth))
    }

    nonisolated static func maximumLength(regionWidth: CGFloat) -> CGFloat {
        max(minimumConcealingLength, (regionWidth - overflowMargin - itemPadding).rounded(.down))
    }

    private func apply(
        _ geometry: AccessibilityService.MenuBarGeometry,
        boundaryX: CGFloat,
        regionWidth: CGFloat,
        screenHeight: CGFloat
    ) {
        guard isEnabled else { return }
        log.debug("""
            Read: item=\(geometry.itemFrame.map { "\($0.minX)…\($0.maxX)" } ?? "none", privacy: .public) \
            neighbor=\(geometry.rightNeighborMinX.map { "\($0)" } ?? "none", privacy: .public) \
            overflow=\(geometry.overflowButtonFrame.map { "\($0.minX)" } ?? "none", privacy: .public) \
            expanded=\(geometry.overflowIsExpanded, privacy: .public) length=\(self.attemptedLength ?? 0, privacy: .public)
            """)
        overflowFrame = geometry.overflowButtonFrame
        overflowIsExpanded = geometry.overflowIsExpanded
        defer { updateShield(screenHeight: screenHeight) }

        // The user spread the overflow out (»). Leave the layout alone until
        // they collapse it again.
        if geometry.overflowIsExpanded { return }

        guard let attempted = attemptedLength else {
            startConcealing(geometry, boundaryX: boundaryX, regionWidth: regionWidth)
            return
        }

        guard let frame = geometry.itemFrame else {
            handleMiss(attempted: attempted)
            return
        }

        missedReads = 0
        lastGoodLength = attempted
        state = .concealing

        let rightEdge = geometry.rightNeighborMinX ?? frame.maxX
        lastRightEdge = rightEdge
        guard var target = Self.targetLength(rightEdgeX: rightEdge, boundaryX: boundaryX, regionWidth: regionWidth) else {
            return
        }
        if let ceiling {
            if abs(ceiling.rightEdge - rightEdge) < 8 {
                target = min(target, ceiling.length)
            } else {
                self.ceiling = nil
            }
        }

        guard abs(target - attempted) > Self.growthThreshold else {
            pendingGrowth = nil
            return
        }
        if target < attempted {
            // Something appeared on the right. Shrinking is always safe.
            pendingGrowth = nil
            setLength(target, reason: "right neighbor moved to \(rightEdge)")
            return
        }
        // Grow only once two reads agree, so one transient frame from a
        // reflow cannot widen NBar.
        if let pending = pendingGrowth, abs(pending - target) <= 4 {
            pendingGrowth = nil
            setLength(target, reason: "room freed up to \(rightEdge)")
        } else {
            pendingGrowth = target
        }
    }

    private func startConcealing(
        _ geometry: AccessibilityService.MenuBarGeometry,
        boundaryX: CGFloat,
        regionWidth: CGFloat
    ) {
        guard let frame = geometry.itemFrame else {
            state = .needsPlacement
            return
        }
        let rightEdge = geometry.rightNeighborMinX ?? frame.maxX
        lastRightEdge = rightEdge
        guard let length = Self.targetLength(rightEdgeX: rightEdge, boundaryX: boundaryX, regionWidth: regionWidth) else {
            state = .nothingToHide
            return
        }
        missedReads = 0
        setLength(length, reason: "start, right edge \(rightEdge)")
    }

    /// NBar's widened item was not drawn, or « is drawn on top of it.
    private func handleMiss(attempted: CGFloat) {
        // MenuBarAgent animates for a moment after a change. Only treat
        // the item as not fitting after two consecutive misses.
        missedReads += 1
        guard missedReads >= 2 else { return }
        missedReads = 0
        pendingGrowth = nil

        let smaller = attempted - Self.shrinkStep
        if let lastRightEdge {
            ceiling = (lastRightEdge, smaller)
        }
        // Go straight back to the last width that fit when there is one.
        let next: CGFloat
        if let lastGoodLength, lastGoodLength < attempted {
            next = lastGoodLength
        } else {
            next = smaller
        }
        if next >= Self.minimumConcealingLength {
            setLength(next, reason: "length \(attempted) did not fit")
        } else {
            log.notice("Nothing fits left of NBar; showing NBar at normal size")
            attemptedLength = nil
            lastGoodLength = nil
            applyLength(nil, showsMark: true)
            state = .nothingToHide
        }
    }

    private func setLength(_ length: CGFloat, reason: String) {
        log.notice("Length \(self.attemptedLength ?? 0, privacy: .public) → \(length, privacy: .public): \(reason, privacy: .public)")
        attemptedLength = length
        applyLength(length, showsMark: false)
    }

    // MARK: Clicks on «

    private func shouldIntercept(_ point: CGPoint) -> Bool {
        guard isEnabled, state != .disabled, state != .unsupported, point.y < 50 else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0

        if let shieldFrame = shield.visibleFrame {
            let axFrame = Self.cocoaFrame(fromAX: shieldFrame, primaryScreenHeight: primaryHeight)
            if axFrame.contains(point) { return true }
        }
        if !overflowIsExpanded, let overflowFrame, overflowFrame.insetBy(dx: -3, dy: -3).contains(point) {
            return true
        }
        // « may have moved since the last read. Ask the system what is there.
        let hit = accessibility.overflowButton(at: point)
        return hit.isOverflowButton && !hit.isExpanded
    }

    // MARK: Drawing

    /// While collapsing, NBar's mark lives on the shield over «. Otherwise
    /// the mark is drawn in NBar's own status item.
    private func updateShield(screenHeight: CGFloat) {
        guard state == .concealing, !overflowIsExpanded, let overflowFrame else {
            shield.hide()
            if attemptedLength != nil {
                // No « to cover. Keep NBar recognizable in its own item.
                setMarkVisibleInItem(true)
            }
            return
        }
        shield.show(over: Self.cocoaFrame(fromAX: overflowFrame, primaryScreenHeight: screenHeight))
        setMarkVisibleInItem(false)
    }

    private func setMarkVisibleInItem(_ visible: Bool) {
        guard visible != markVisibleInItem else { return }
        markVisibleInItem = visible
        statusItem.button?.image = Self.makeImage(width: statusItem.length > 0 ? statusItem.length : 22, showsMark: visible)
    }

    /// Sets NBar's item length. `nil` means the normal square size.
    private func applyLength(_ length: CGFloat?, showsMark: Bool) {
        let target = length ?? NSStatusItem.squareLength
        let needsImage = statusItem.button?.image == nil || markVisibleInItem != showsMark
        if statusItem.length == target, !needsImage { return }

        markVisibleInItem = showsMark
        statusItem.length = target
        statusItem.button?.image = Self.makeImage(width: length ?? 22, showsMark: showsMark)
        statusItem.button?.imagePosition = .imageOnly
    }

    /// Draws the mark at the right edge of a possibly wide item, so it stays
    /// where the user placed NBar.
    private static func makeImage(width: CGFloat, showsMark: Bool) -> NSImage {
        let size = NSSize(width: max(22, width), height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard showsMark else { return true }
            let markSize: CGFloat = 16
            BrandMark.draw(
                in: CGRect(x: rect.maxX - 11 - markSize / 2, y: rect.midY - markSize / 2, width: markSize, height: markSize),
                color: .black
            )
            return true
        }
        image.isTemplate = true
        return image
    }
}
