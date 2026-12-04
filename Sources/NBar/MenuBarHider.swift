import AppKit
import Combine
import OSLog

/// Collapses the status items to the left of NBar's own item.
///
/// macOS 27 draws every status item in MenuBarAgent and moves items that do
/// not fit into its own overflow (the « button). NBar widens its own item to
/// fill the space between the start of the status area and NBar, so every
/// item to its left overflows. The collapsed items stay reachable through
/// Accessibility from NBar's panel. NBar draws its mark over « and intercepts
/// clicks on it, so a click opens NBar instead of spreading the collapsed
/// items. No private API is used.
///
/// macOS 27 behaviors that shape this design:
/// - Items from one app overflow as a group, so NBar must own exactly one
///   status item. A separate spacer item would drag NBar into the overflow.
/// - Each display lays out the same items independently, but an item has one
///   width everywhere. NBar sizes itself for one display, chosen by
///   `CollapseDisplayMode`.
/// - If the widened item does not fit, MenuBarAgent overflows it or draws «
///   on top of it. NBar then shrinks, and never grows past a width that did
///   not fit.
/// - Every width change makes MenuBarAgent reflow and animate the bar.
///   NBar waits for the bar to settle before it changes the width again.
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
    /// How long MenuBarAgent takes to finish reflowing after a change.
    nonisolated static let settleTime: TimeInterval = 1.2

    /// Returns the item length that fills the menu bar from `boundaryX` to
    /// `itemMaxX`, or nil when there is no room to hide anything.
    nonisolated static func concealingLength(itemMaxX: CGFloat, boundaryX: CGFloat) -> CGFloat? {
        let length = (itemMaxX - boundaryX - overflowMargin - itemPadding).rounded(.down)
        return length >= minimumConcealingLength ? length : nil
    }

    /// The width NBar should have, measured to the item on its right.
    ///
    /// The limit comes from the right neighbor, not NBar's own right edge:
    /// NBar's edge moves as NBar grows, and measuring from it made NBar grow
    /// without end until macOS discarded it. The result is also capped at the
    /// status area, since macOS 27 drops any status item wider than that.
    nonisolated static func targetLength(rightEdgeX: CGFloat, boundaryX: CGFloat, regionWidth: CGFloat) -> CGFloat? {
        guard let length = concealingLength(itemMaxX: rightEdgeX, boundaryX: boundaryX) else { return nil }
        return min(length, maximumLength(regionWidth: regionWidth))
    }

    nonisolated static func maximumLength(regionWidth: CGFloat) -> CGFloat {
        max(minimumConcealingLength, (regionWidth - overflowMargin - itemPadding).rounded(.down))
    }

    /// Converts between global display frames (origin at the top left of the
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

    /// The display NBar collapses icons on.
    nonisolated static func collapseDisplay(
        mode: CollapseDisplayMode,
        displays: [MenuBarDisplay],
        mouseDisplay: MenuBarDisplay?
    ) -> MenuBarDisplay? {
        switch mode {
        case .notchedDisplay:
            displays.first { $0.notchMaxX != nil } ?? displays.first
        case .followMouse:
            mouseDisplay ?? displays.first
        }
    }

    enum State: Equatable {
        case disabled
        /// macOS before 27 has no system overflow to collapse items into.
        case unsupported
        case concealing
        /// NBar's item is not drawn in the visible bar, so it cannot be sized.
        case needsPlacement
        /// NBar sits too close to the start of the status area.
        case nothingToHide
        /// Paused while NBar rearranges items.
        case suspended
    }

    var onStateChange: ((State) -> Void)?
    var onActivate: (() -> Void)?
    var onContextMenu: (() -> Void)?
    /// NBar sits in the overflow and the person just spread it out, so NBar's
    /// icon is drawn and can move itself into place.
    var onPlacementOpportunity: (() -> Void)?

    private let statusItem: NSStatusItem
    private let accessibility: AccessibilityService
    private let preferences: Preferences
    private let shield = OverflowShield()
    /// NBar's mark on displays NBar is not sized for, where its item is blank.
    private var marks: [CGDirectDisplayID: OverflowShield] = [:]
    private let interceptor = OverflowClickInterceptor()
    private let queue = DispatchQueue(label: "io.github.jackzhoumg.nbar.menu-bar-geometry", qos: .utility)
    private let log = Logger(subsystem: "io.github.jackzhoumg.nbar", category: "MenuBarHider")
    private var timer: Timer?
    private var isMeasuring = false
    private var isSuspended = false
    private var cancellables: Set<AnyCancellable> = []

    /// The display NBar is sized for, and one the mouse moved to.
    private(set) var targetDisplay: MenuBarDisplay?
    private var candidateDisplay: MenuBarDisplay?

    /// Length currently in use, nil while NBar is at its normal size.
    private var attemptedLength: CGFloat?
    /// The last length at which NBar was drawn.
    private var lastGoodLength: CGFloat?
    /// A larger length seen in one read, applied only if the next agrees.
    private var pendingGrowth: CGFloat?
    /// Consecutive reads in which the widened item did not fit.
    private var missedReads = 0
    /// The left edge of NBar's right neighbor, and the status area's start,
    /// in the last read.
    private var lastRightEdge: CGFloat?
    private var lastBoundary: CGFloat?
    /// The largest length known to fit for a given right edge.
    private var ceiling: (rightEdge: CGFloat, length: CGFloat)?
    private var lastChange = Date.distantPast
    private var markVisibleInItem = true

    /// The latest read of the target display.
    private(set) var snapshot = MenuBarSnapshot()
    private(set) var itemFrame: CGRect?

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

    var isEnabled: Bool { preferences.hidesOriginalItems }

    init(statusItem: NSStatusItem, accessibility: AccessibilityService, preferences: Preferences) {
        self.statusItem = statusItem
        self.accessibility = accessibility
        self.preferences = preferences

        shield.onClick = { [weak self] in self?.onActivate?() }
        shield.onRightClick = { [weak self] in self?.onContextMenu?() }
        interceptor.shouldIntercept = { [weak self] point in self?.shouldIntercept(point) ?? false }
        interceptor.onClick = { [weak self] isRight in
            isRight ? self?.onContextMenu?() : self?.onActivate?()
        }
        applyLength(nil, showsMark: true)

        preferences.$hidesOriginalItems.dropFirst().removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.reset() } }
            .store(in: &cancellables)
        preferences.$displayMode.dropFirst().removeDuplicates()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.targetDisplay = nil
                    self?.reset()
                }
            }
            .store(in: &cancellables)
    }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
        update()
    }

    /// Returns NBar to its normal size and measures again from scratch.
    /// Used when the screen changes or a setting is toggled.
    func reset() {
        attemptedLength = nil
        lastGoodLength = nil
        pendingGrowth = nil
        missedReads = 0
        ceiling = nil
        lastRightEdge = nil
        lastBoundary = nil
        itemFrame = nil
        lastChange = Date()
        hideAllMarks()
        applyLength(nil, showsMark: true)
        update()
    }

    /// Stops collapsing and returns NBar to its normal size, so items can be
    /// rearranged. Clicks on « reach macOS while suspended.
    func suspend() {
        isSuspended = true
        attemptedLength = nil
        hideAllMarks()
        applyLength(nil, showsMark: true)
        state = .suspended
    }

    func resume() {
        isSuspended = false
        state = .disabled
        reset()
    }

    func setPanelOpen(_ open: Bool) {
        shield.setHighlighted(open)
        marks.values.forEach { $0.setHighlighted(open) }
    }

    func update() {
        guard isSupported else {
            state = .unsupported
            return
        }
        guard !isSuspended else { return }
        guard isEnabled, accessibility.isTrusted else {
            attemptedLength = nil
            hideAllMarks()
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
        chooseTargetDisplay()
        guard let display = targetDisplay, !isMeasuring else { return }
        isMeasuring = true

        let pid = ProcessInfo.processInfo.processIdentifier
        let service = accessibility
        let others = MenuBarDisplay.all().filter { $0 != display }

        queue.async { [weak self] in
            let snapshot = service.menuBarSnapshot(on: display.bounds)
            let menusWidth = display.notchMaxX == nil ? service.applicationMenusWidth() : nil
            // Where NBar's item sits on the other displays, for its mark.
            let otherFrames = others.compactMap { other -> (CGDirectDisplayID, CGRect)? in
                service.menuBarSnapshot(on: other.bounds).drawnFrames(ownedBy: pid).first.map { (other.id, $0) }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isMeasuring = false
                guard !self.isSuspended, self.targetDisplay == display else { return }
                self.apply(snapshot, pid: pid, display: display, appMenusWidth: menusWidth)
                self.updateMarks(on: Dictionary(otherFrames, uniquingKeysWith: { first, _ in first }))
            }
        }
    }

    /// Picks the display to size NBar for. When following the mouse, a switch
    /// waits until the mouse has stayed on the new display for two reads, so
    /// passing over another display does not reflow the menu bar.
    private func chooseTargetDisplay() {
        let displays = MenuBarDisplay.all()
        if let current = targetDisplay, !displays.contains(current) {
            targetDisplay = nil
        }
        let wanted = Self.collapseDisplay(
            mode: preferences.displayMode,
            displays: displays,
            mouseDisplay: MenuBarDisplay.underMouse()
        )
        guard let wanted else { return }
        guard let current = targetDisplay else {
            targetDisplay = wanted
            return
        }
        guard wanted != current else {
            candidateDisplay = nil
            return
        }
        if preferences.displayMode == .notchedDisplay || candidateDisplay == wanted {
            log.notice("Collapsing on display \(wanted.id, privacy: .public)")
            candidateDisplay = nil
            targetDisplay = wanted
            reset()
        } else {
            candidateDisplay = wanted
        }
    }

    // MARK: Sizing

    private func apply(_ snapshot: MenuBarSnapshot, pid: pid_t, display: MenuBarDisplay, appMenusWidth: CGFloat?) {
        guard isEnabled else { return }
        var boundaryX = display.statusAreaMinX(appMenusWidth: appMenusWidth)
        // Without a notch the status area ends at the app menus, which are
        // only estimated. Once something overflows, macOS puts « exactly at
        // the start of the status area, so use that instead.
        if display.notchMaxX == nil, !snapshot.overflowIsExpanded, let overflow = snapshot.overflowButtonFrame {
            boundaryX = overflow.minX - 4
        }
        let regionWidth = display.bounds.maxX - boundaryX
        let frame = snapshot.drawnFrame(ownedBy: pid, minimumX: boundaryX)
        self.snapshot = snapshot
        itemFrame = frame

        log.debug("""
            Read display=\(display.id, privacy: .public) item=\(frame.map { "\($0.minX)…\($0.maxX)" } ?? "none", privacy: .public) \
            boundary=\(boundaryX, privacy: .public) \
            overflow=\(snapshot.overflowButtonFrame.map { "\($0.minX)" } ?? "none", privacy: .public) \
            expanded=\(snapshot.overflowIsExpanded, privacy: .public) length=\(self.attemptedLength ?? 0, privacy: .public)
            """)
        defer { updateShield() }

        // The user spread the overflow out (»). Leave the layout alone until
        // they collapse it again.
        if snapshot.overflowIsExpanded {
            if attemptedLength == nil, state == .needsPlacement, !snapshot.drawnFrames(ownedBy: pid).isEmpty {
                onPlacementOpportunity?()
            }
            return
        }

        // MenuBarAgent is still animating the last change. Its frames are
        // in motion, so wait instead of reacting to them.
        let isSettling = Date().timeIntervalSince(lastChange) < Self.settleTime

        guard let attempted = attemptedLength else {
            guard !isSettling else { return }
            startConcealing(snapshot, frame: frame, pid: pid, boundaryX: boundaryX, regionWidth: regionWidth)
            return
        }
        guard let frame else {
            if !isSettling { handleMiss(attempted: attempted) }
            return
        }

        missedReads = 0
        lastGoodLength = attempted
        state = .concealing
        guard !isSettling else { return }

        let rightEdge = snapshot.rightNeighborMinX(of: frame, excluding: pid) ?? frame.maxX
        let rightEdgeMoved = lastRightEdge.map { abs($0 - rightEdge) >= 4 } ?? true
        let boundaryMoved = lastBoundary.map { abs($0 - boundaryX) >= 4 } ?? false
        lastRightEdge = rightEdge
        lastBoundary = boundaryX
        guard var target = Self.targetLength(rightEdgeX: rightEdge, boundaryX: boundaryX, regionWidth: regionWidth) else {
            return
        }
        if let ceiling {
            if abs(ceiling.rightEdge - rightEdge) < 8, !boundaryMoved {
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
            // Something appeared on the right, or the app menus got wider.
            // Shrinking is always safe.
            pendingGrowth = nil
            setLength(target, reason: "status area narrowed to \(boundaryX)…\(rightEdge)")
            return
        }
        // The app menus changed while the right side stayed put: that is a
        // real change, not a reflow in progress, so follow it at once.
        if boundaryMoved, !rightEdgeMoved {
            pendingGrowth = nil
            setLength(target, reason: "app menus moved to \(boundaryX)")
            return
        }
        // Otherwise grow only once two reads agree, so one transient frame
        // from a reflow cannot widen NBar.
        if let pending = pendingGrowth, abs(pending - target) <= 4 {
            pendingGrowth = nil
            setLength(target, reason: "room freed up to \(rightEdge)")
        } else {
            pendingGrowth = target
        }
    }

    private func startConcealing(
        _ snapshot: MenuBarSnapshot,
        frame: CGRect?,
        pid: pid_t,
        boundaryX: CGFloat,
        regionWidth: CGFloat
    ) {
        guard let frame else {
            state = snapshot.hasMenuBar ? .needsPlacement : .disabled
            return
        }
        let rightEdge = snapshot.rightNeighborMinX(of: frame, excluding: pid) ?? frame.maxX
        lastRightEdge = rightEdge
        lastBoundary = boundaryX
        guard let length = Self.targetLength(rightEdgeX: rightEdge, boundaryX: boundaryX, regionWidth: regionWidth) else {
            // The icons kept right of NBar can fill the bar by themselves, so
            // everything left of NBar is already in the overflow at NBar's
            // normal size. That is collapsed too; only « needs taking over.
            state = Self.everythingLeftIsCollapsed(snapshot, nbar: frame, pid: pid) ? .concealing : .nothingToHide
            return
        }
        missedReads = 0
        setLength(length, reason: "start, status area \(boundaryX)…\(rightEdge)")
    }

    /// Whether « exists and no app icon is drawn left of NBar.
    nonisolated static func everythingLeftIsCollapsed(_ snapshot: MenuBarSnapshot, nbar: CGRect, pid: pid_t) -> Bool {
        guard snapshot.overflowButtonFrame != nil else { return false }
        return !snapshot.containers.contains { container in
            container.isDrawn && container.owner != nil && container.owner != pid && container.frame.maxX <= nbar.minX + 2
        }
    }

    /// NBar's widened item was not drawn, or « is drawn on top of it.
    private func handleMiss(attempted: CGFloat) {
        // Only treat the item as not fitting after two consecutive misses.
        missedReads += 1
        guard missedReads >= 2 else { return }
        missedReads = 0
        pendingGrowth = nil

        // Large items shrink faster, so a big overshoot recovers quickly.
        let smaller = attempted - max(Self.shrinkStep, (attempted * 0.12).rounded())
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
            lastChange = Date()
            applyLength(nil, showsMark: true)
            state = .nothingToHide
        }
    }

    private func setLength(_ length: CGFloat, reason: String) {
        log.notice("Length \(self.attemptedLength ?? 0, privacy: .public) → \(length, privacy: .public): \(reason, privacy: .public)")
        attemptedLength = length
        lastChange = Date()
        applyLength(length, showsMark: false)
    }

    // MARK: Clicks on «

    private func shouldIntercept(_ point: CGPoint) -> Bool {
        // Before NBar has collapsed anything, « belongs to the user: they may
        // need it to find NBar's own icon.
        guard isEnabled, !isSuspended, state == .concealing else { return false }
        // Only clicks in a menu bar strip can land on «.
        guard MenuBarDisplay.all().contains(where: { $0.menuBarStrip.contains(point) }) else { return false }

        if let shieldFrame = shield.visibleFrame {
            let globalFrame = Self.cocoaFrame(fromAX: shieldFrame, primaryScreenHeight: MenuBarDisplay.primaryHeight)
            if globalFrame.contains(point) { return true }
        }
        if !snapshot.overflowIsExpanded,
           let overflowFrame = snapshot.overflowButtonFrame,
           overflowFrame.insetBy(dx: -3, dy: -3).contains(point) {
            return true
        }
        // « may have moved since the last read.
        guard let target = targetDisplay, target.menuBarStrip.contains(point) else { return false }
        let hit = accessibility.overflowButton(at: point)
        return hit.isOverflowButton && !hit.isExpanded
    }

    // MARK: Drawing

    /// While collapsing, NBar's mark lives on the shield over «. Otherwise
    /// the mark is drawn in NBar's own status item.
    private func updateShield() {
        guard state == .concealing, !snapshot.overflowIsExpanded, let overflowFrame = snapshot.overflowButtonFrame else {
            shield.hide()
            if attemptedLength != nil {
                // No « to cover. Keep NBar recognizable in its own item.
                setMarkVisibleInItem(true)
            }
            return
        }
        shield.show(over: Self.cocoaFrame(fromAX: overflowFrame, primaryScreenHeight: MenuBarDisplay.primaryHeight))
        setMarkVisibleInItem(false)
    }

    /// While the item is blank, other displays show NBar's mark at the right
    /// end of NBar's item, where the mark would normally be drawn. Clicks
    /// pass through to the item itself.
    private func updateMarks(on frames: [CGDirectDisplayID: CGRect]) {
        guard !markVisibleInItem else {
            hideAllMarks(keepingShield: true)
            return
        }
        for (id, mark) in marks where frames[id] == nil {
            mark.hide()
        }
        // NBar's item has the width it needs on the collapsing display, which
        // shows as blank space elsewhere. Fill that space with a capsule that
        // reads as NBar's button: the mark and how many icons it holds.
        let collapsed = snapshot.containers.filter { container in
            !container.isDrawn && container.owner.map { $0 != ProcessInfo.processInfo.processIdentifier } ?? false
        }.count
        let badge = collapsed > 0 ? "\(collapsed)" : nil
        for (id, itemFrame) in frames {
            let mark = marks[id] ?? makeMark(for: id)
            let capsule = itemFrame.insetBy(dx: 3, dy: 0)
            mark.show(filling: Self.cocoaFrame(fromAX: capsule, primaryScreenHeight: MenuBarDisplay.primaryHeight), badge: badge)
        }
    }

    private func makeMark(for id: CGDirectDisplayID) -> OverflowShield {
        let mark = OverflowShield(showsBackground: true)
        mark.passesClicksThrough = true
        marks[id] = mark
        return mark
    }

    private func hideAllMarks(keepingShield: Bool = false) {
        if !keepingShield { shield.hide() }
        marks.values.forEach { $0.hide() }
    }

    private func setMarkVisibleInItem(_ visible: Bool) {
        guard visible != markVisibleInItem else { return }
        markVisibleInItem = visible
        statusItem.button?.image = Self.makeImage(width: statusItem.length > 0 ? statusItem.length : 22, showsMark: visible)
        if visible { hideAllMarks(keepingShield: true) }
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
