import AppKit
import OSLog

/// Moves a status item to the other side of NBar, which decides whether the
/// item stays visible in the menu bar or collapses into NBar.
///
/// macOS 27 keeps the order of status items itself and offers no API to
/// change it. The only way is the gesture a person would use: hold ⌘ and
/// drag the item. NBar posts that gesture, then checks the result.
///
/// An item can only be dragged while MenuBarAgent draws it. NBar returns to
/// its normal size first, so collapsed items get a chance to appear. Items
/// that still do not fit stay in the system overflow; on a Mac with an
/// external display they usually fit there, and NBar drags them on that
/// display instead.
@MainActor
final class MenuBarArranger {
    enum Outcome: Equatable {
        case moved
        case alreadyThere
        /// The item is not drawn on any display, so it cannot be dragged.
        case notDrawn
        case nbarNotDrawn
        /// Keeping the item would leave no room for NBar's own icon, which
        /// macOS would then move into the overflow.
        case noRoom
        case userBusy
        case failed
    }

    private let accessibility: AccessibilityService
    private let hider: MenuBarHider
    private let log = Logger(subsystem: "io.github.jackzhoumg.nbar", category: "MenuBarArranger")
    private(set) var isBusy = false

    init(accessibility: AccessibilityService, hider: MenuBarHider) {
        self.accessibility = accessibility
        self.hider = hider
    }

    /// Moves `item` right of NBar (`keepVisible`) or left of it.
    func move(_ item: StatusBarItem, keepVisible: Bool) async -> Outcome {
        guard !isBusy else { return .failed }
        isBusy = true
        hider.suspend()
        defer {
            hider.resume()
            isBusy = false
        }

        // Let MenuBarAgent lay out the bar with NBar at its normal size.
        try? await Task.sleep(for: .milliseconds(900))

        guard await waitForIdleInput() else { return .userBusy }

        let pid = ProcessInfo.processInfo.processIdentifier
        let layouts = await readAllDisplays()
        if keepVisible, let target = hider.targetDisplay,
           let layout = layouts.first(where: { $0.display == target }),
           let width = layouts.lazy.compactMap({ $0.snapshot.drawnFrame(ofItemAt: item.ownerItemIndex, ownedBy: item.ownerPID)?.width }).first,
           let free = Self.freeSpaceRightOfNBar(in: layout.snapshot, display: target, pid: pid),
           free < width + 12 {
            log.notice("No room to keep \(item.ownerName, privacy: .public): \(free) free, \(width) needed")
            return .noRoom
        }

        // Prefer the display the mouse is on, then any display that draws both.
        let mouseDisplay = MenuBarDisplay.underMouse()
        let ordered = layouts.filter { $0.display == mouseDisplay } + layouts.filter { $0.display != mouseDisplay }
        guard ordered.contains(where: { $0.snapshot.drawnFrames(ownedBy: pid).first != nil }) else {
            return .nbarNotDrawn
        }

        for layout in ordered {
            guard
                let nbar = layout.snapshot.drawnFrames(ownedBy: pid).first,
                let itemFrame = layout.snapshot.drawnFrame(ofItemAt: item.ownerItemIndex, ownedBy: item.ownerPID)
            else { continue }

            let isRight = itemFrame.minX >= nbar.maxX - 2
            if isRight == keepVisible { return .alreadyThere }

            // Dropping a few points inside a neighbor places the item just
            // before it. Right of NBar: before NBar's right neighbor, or just
            // past NBar. Left of NBar: before NBar itself.
            let dropX: CGFloat
            if keepVisible {
                dropX = (layout.snapshot.rightNeighborMinX(of: nbar, excluding: pid) ?? nbar.maxX) + 5
            } else {
                dropX = nbar.minX + 5
            }
            let y = itemFrame.midY
            log.notice("Dragging \(item.ownerName, privacy: .public) from \(itemFrame.midX) to \(dropX) on display \(layout.display.id)")
            await CommandDrag.perform(from: CGPoint(x: itemFrame.midX, y: y), to: CGPoint(x: dropX, y: y))

            try? await Task.sleep(for: .milliseconds(900))
            let after = accessibility.menuBarSnapshot(on: layout.display.bounds)
            guard
                let nbarAfter = after.drawnFrames(ownedBy: pid).first,
                let itemAfter = after.drawnFrame(ofItemAt: item.ownerItemIndex, ownedBy: item.ownerPID)
            else {
                // Moved left of NBar on a crowded bar: it went into the overflow.
                return keepVisible ? .failed : .moved
            }
            let nowRight = itemAfter.minX >= nbarAfter.maxX - 2
            return nowRight == keepVisible ? .moved : .failed
        }
        return .notDrawn
    }

    /// Moves NBar's own icon just left of the system icons (input source,
    /// Control Center, clock), so every third-party icon ends up on its left
    /// and collapses. This is the step people otherwise do by ⌘-dragging.
    ///
    /// NBar's icon must be drawn somewhere. When it sits in the system
    /// overflow, the person opens « once and NBar drags itself from there.
    func placeNBar() async -> Outcome {
        guard !isBusy else { return .failed }
        isBusy = true
        hider.suspend()
        defer {
            hider.resume()
            isBusy = false
        }
        try? await Task.sleep(for: .milliseconds(900))
        guard await waitForIdleInput() else { return .userBusy }

        let pid = ProcessInfo.processInfo.processIdentifier
        let layouts = await readAllDisplays()
        let preferred = Self.preferredDisplayOrder(layouts.map(\.display))
        for display in preferred {
            guard
                let layout = layouts.first(where: { $0.display == display }),
                let nbar = layout.snapshot.drawnFrames(ownedBy: pid).first,
                let system = Self.firstSystemItem(in: layout.snapshot, display: display)
            else { continue }

            // Already directly left of the system icons, with nothing between.
            let between = layout.snapshot.containers.filter {
                $0.isDrawn && $0.owner != pid && $0.frame.minX >= nbar.maxX - 2 && $0.frame.maxX <= system.minX + 2
            }
            if between.isEmpty, nbar.maxX <= system.minX + 2 { return .alreadyThere }

            log.notice("Placing NBar from \(nbar.midX) to \(system.minX + 5) on display \(display.id)")
            await CommandDrag.perform(
                from: CGPoint(x: nbar.maxX - 11, y: nbar.midY),
                to: CGPoint(x: system.minX + 5, y: nbar.midY)
            )
            try? await Task.sleep(for: .milliseconds(900))
            let after = accessibility.menuBarSnapshot(on: display.bounds)
            guard
                let nbarAfter = after.drawnFrames(ownedBy: pid).first,
                let systemAfter = Self.firstSystemItem(in: after, display: display)
            else { return .failed }
            return nbarAfter.maxX <= systemAfter.minX + 2 ? .moved : .failed
        }
        return .nbarNotDrawn
    }

    /// Space left between the start of the status area and the system icons
    /// once everything left of NBar is collapsed: what remains after «,
    /// NBar's own icon and the icons already kept right of NBar.
    static func freeSpaceRightOfNBar(in snapshot: MenuBarSnapshot, display: MenuBarDisplay, pid: pid_t) -> CGFloat? {
        guard
            let nbar = snapshot.drawnFrames(ownedBy: pid).first,
            let system = firstSystemItem(in: snapshot, display: display)
        else { return nil }
        // MenuBarAgent leaves a gap between the notch and «, so measure from
        // « itself when it is there.
        let areaStart = display.notchMaxX ?? display.bounds.minX
        let start = max(areaStart, snapshot.overflowButtonFrame?.minX ?? areaStart)
        let overflowWidth = (snapshot.overflowButtonFrame?.width ?? 18) + 8
        let kept = snapshot.containers
            .filter { $0.isDrawn && $0.owner != pid && $0.frame.minX >= nbar.maxX - 2 && $0.frame.maxX <= system.minX + 2 }
            .reduce(0) { $0 + $1.frame.width }
        return system.minX - start - overflowWidth - nbar.width - kept
    }

    /// The notched display first, where placement matters most.
    private static func preferredDisplayOrder(_ displays: [MenuBarDisplay]) -> [MenuBarDisplay] {
        displays.filter { $0.notchMaxX != nil } + displays.filter { $0.notchMaxX == nil }
    }

    /// The leftmost Apple status item in the status area: the input source,
    /// Control Center and the clock are drawn by Apple processes.
    static func firstSystemItem(in snapshot: MenuBarSnapshot, display: MenuBarDisplay) -> CGRect? {
        let start = display.notchMaxX ?? (snapshot.overflowButtonFrame?.maxX ?? display.bounds.minX)
        return snapshot.containers
            .filter { container in
                guard container.isDrawn, container.frame.minX >= start - 4 else { return false }
                guard let owner = container.owner else { return true }
                let bundleID = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier
                return AccessibilityService.isSystemOwner(bundleIdentifier: bundleID)
            }
            .map(\.frame)
            .min { $0.minX < $1.minX }
    }

    /// Clicks an item that is drawn in the menu bar, where it is drawn.
    ///
    /// Accessibility reports a status item's position on one display only,
    /// and an app opens its menu there. For an item kept in the menu bar
    /// that can be another display, so click the icon itself instead.
    func clickDrawnItem(_ item: StatusBarItem, secondary: Bool) async -> Bool {
        guard isKeptVisible(item),
              let frame = hider.snapshot.drawnFrame(ofItemAt: item.ownerItemIndex, ownedBy: item.ownerPID)
        else { return false }
        await PostedClick.perform(at: CGPoint(x: frame.midX, y: frame.midY), right: secondary)
        return true
    }

    /// Whether `item` sits right of NBar, so it stays in the menu bar.
    func isKeptVisible(_ item: StatusBarItem) -> Bool {
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let nbar = hider.itemFrame ?? hider.snapshot.drawnFrames(ownedBy: pid).first else { return false }
        return hider.snapshot.isShownRightOf(nbar, itemAt: item.ownerItemIndex, ownedBy: item.ownerPID)
    }

    private struct Layout {
        let display: MenuBarDisplay
        let snapshot: MenuBarSnapshot
    }

    private func readAllDisplays() async -> [Layout] {
        let service = accessibility
        let displays = MenuBarDisplay.all()
        return await Task.detached(priority: .userInitiated) {
            displays.map { Layout(display: $0, snapshot: service.menuBarSnapshot(on: $0.bounds)) }
        }.value
    }

    /// Waits until no mouse button or modifier key is held, so the posted
    /// ⌘-drag does not mix with what the person is doing.
    private func waitForIdleInput() async -> Bool {
        for _ in 0 ..< 30 {
            let buttons = NSEvent.pressedMouseButtons
            let modifiers = NSEvent.modifierFlags.intersection([.command, .option, .control, .shift])
            if buttons == 0, modifiers.isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}

/// Posts a ⌘-drag in global display coordinates and puts the pointer back.
///
/// MenuBarAgent only accepts the drag from the HID event source, after the
/// button has been held for a moment, with steady drag samples: the same
/// shape as a person's drag.
enum CommandDrag {
    @MainActor
    static func perform(from start: CGPoint, to end: CGPoint) async {
        let source = CGEventSource(stateID: .hidSystemState)
        let original = CGEvent(source: nil)?.location ?? start

        func mouse(_ type: CGEventType, at point: CGPoint) -> CGEvent? {
            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = [.maskCommand, .maskNonCoalesced]
            return event
        }
        let commandDown = CGEvent(keyboardEventSource: source, virtualKey: 0x37, keyDown: true)
        commandDown?.flags = .maskCommand
        let commandUp = CGEvent(keyboardEventSource: source, virtualKey: 0x37, keyDown: false)

        CGWarpMouseCursorPosition(start)
        commandDown?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(25))
        mouse(.mouseMoved, at: start)?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(40))
        mouse(.leftMouseDown, at: start)?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(350))

        let steps = max(12, Int(abs(end.x - start.x) / 6))
        for index in 1 ... steps {
            let progress = CGFloat(index) / CGFloat(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress)
            mouse(.leftMouseDragged, at: point)?.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(12))
        }
        try? await Task.sleep(for: .milliseconds(250))
        mouse(.leftMouseUp, at: end)?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(20))
        commandUp?.post(tap: .cghidEventTap)
        CGWarpMouseCursorPosition(original)
    }
}

/// Posts a click in global display coordinates and puts the pointer back.
enum PostedClick {
    @MainActor
    static func perform(at point: CGPoint, right: Bool) async {
        let source = CGEventSource(stateID: .hidSystemState)
        let original = CGEvent(source: nil)?.location ?? point
        let button: CGMouseButton = right ? .right : .left
        let (down, up): (CGEventType, CGEventType) = right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        CGWarpMouseCursorPosition(point)
        try? await Task.sleep(for: .milliseconds(40))
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: button)?
            .post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(40))
        for type in [down, up] {
            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
            event?.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(50))
        }
        CGWarpMouseCursorPosition(original)
    }
}
