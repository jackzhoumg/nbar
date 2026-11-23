@preconcurrency import AppKit
@preconcurrency import ApplicationServices
import UniformTypeIdentifiers

final class AccessibilityService: @unchecked Sendable {
    private let lock = NSLock()
    private var elementsByID: [String: AXUIElement] = [:]

    var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    func requestTrust() -> Bool {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }

    func scan() -> [StatusBarItem] {
        guard isTrusted else { return [] }

        var found: [StatusBarItem] = []
        var newElements: [String: AXUIElement] = [:]
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let applications = NSWorkspace.shared.runningApplications
            .filter { !$0.isTerminated && $0.processIdentifier != currentPID }
            .filter { !Self.isSystemOwner(bundleIdentifier: $0.bundleIdentifier) }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }

        for application in applications {
            let appElement = AXUIElementCreateApplication(application.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, 0.15)

            guard let extrasMenu = elementAttribute(appElement, kAXExtrasMenuBarAttribute as String) else {
                continue
            }

            let candidates = actionableDescendants(of: extrasMenu, maximumDepth: 4)
            guard !candidates.isEmpty else { continue }

            let ownerName = application.localizedName
                ?? application.bundleIdentifier
                ?? "未知应用"
            let bundleIdentifier = application.bundleIdentifier
                ?? "pid.\(application.processIdentifier)"
            let icon = application.icon ?? NSWorkspace.shared.icon(for: .application)
            var occurrenceByIdentity: [String: Int] = [:]

            for element in candidates {
                let title = stringAttribute(element, kAXTitleAttribute as String)
                let description = stringAttribute(element, kAXDescriptionAttribute as String)
                let help = stringAttribute(element, kAXHelpAttribute as String)
                let value = stringAttribute(element, kAXValueAttribute as String)
                let identifier = stringAttribute(element, kAXIdentifierAttribute as String)
                let label = StatusItemPresentation.label(
                    title: title,
                    description: description,
                    help: help,
                    ownerName: ownerName
                )
                let itemSubtitle = StatusItemPresentation.subtitle(
                    value: value,
                    help: help,
                    label: label,
                    ownerName: ownerName
                )
                // Titles change (WeChat shows its unread count), so they cannot
                // identify an item. Use the AX identifier, or the position
                // among the app's items.
                let identity = identifier ?? "item"
                let occurrence = occurrenceByIdentity[identity, default: 0]
                occurrenceByIdentity[identity] = occurrence + 1
                let id = "\(bundleIdentifier)::\(identity)::\(occurrence)"

                // The app name is the most recognizable title. The item's own
                // label (an unread count, a status) becomes the detail line.
                let detail: String
                if label != ownerName {
                    detail = label
                } else if itemSubtitle != "菜单栏项目", itemSubtitle != ownerName {
                    detail = itemSubtitle
                } else {
                    detail = ""
                }

                found.append(StatusBarItem(
                    id: id,
                    ownerPID: application.processIdentifier,
                    bundleIdentifier: bundleIdentifier,
                    ownerName: ownerName,
                    title: ownerName,
                    subtitle: detail,
                    icon: icon
                ))
                newElements[id] = element
            }
        }

        lock.lock()
        elementsByID = newElements
        lock.unlock()

        return found.sorted {
            if $0.ownerName == $1.ownerName { return $0.title < $1.title }
            return $0.ownerName < $1.ownerName
        }
    }

    func press(_ item: StatusBarItem) -> Bool {
        lock.lock()
        let element = elementsByID[item.id]
        lock.unlock()

        guard let element else { return false }
        AXUIElementSetMessagingTimeout(element, 0.3)

        let preferredActions = [kAXPressAction as String, kAXShowMenuAction as String]
        let elements = [element] + children(of: element)

        for candidate in elements {
            let availableActions = actionNames(of: candidate)
            for action in preferredActions where availableActions.contains(action) {
                let result = AXUIElementPerformAction(candidate, action as CFString)
                if Self.actionResultWasSuccessful(result) {
                    return true
                }
            }
        }
        return false
    }

    /// Battery, Wi-Fi, clock, Control Center, input sources, Siri and
    /// Spotlight are all published by Apple processes. They stay in the
    /// menu bar and are not listed in NBar.
    static func isSystemOwner(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return bundleIdentifier.hasPrefix("com.apple.")
    }

    /// `.cannotComplete` means the owner did not reply in time. Status items
    /// commonly cause this because the menu they open starts tracking before
    /// the owner answers, so the menu is already on screen.
    static func actionResultWasSuccessful(_ result: AXError) -> Bool {
        result == .success || result == .cannotComplete
    }

    /// What MenuBarAgent is drawing, in AX coordinates (origin top left).
    struct MenuBarGeometry {
        /// NBar's own item, or nil when it is overflowed or not drawn.
        var itemFrame: CGRect?
        /// MenuBarAgent's « overflow button, or nil when nothing overflows.
        var overflowButtonFrame: CGRect?
        /// True while the user has the system overflow spread out (»).
        var overflowIsExpanded = false
        /// Left edge of the first drawn item right of NBar. Unlike NBar's own
        /// frame it does not move when NBar changes width, so it is a stable
        /// limit for how wide NBar may get.
        var rightNeighborMinX: CGFloat?
    }

    private static let menuBarAgentBundleID = "com.apple.MenuBarAgent"

    /// MenuBarAgent labels the button "Show Hidden Menu Bar Items" while the
    /// overflow is collapsed and "Hide Menu Bar Items" while it is spread out.
    static func isExpandedOverflowDescription(_ description: String?) -> Bool {
        guard let text = description?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
        return text.hasPrefix("hide") || text.hasPrefix("隐藏")
    }

    /// Returns whether the element at `point` (AX coordinates) is MenuBarAgent's
    /// overflow button, and whether that overflow is currently spread out.
    /// One AX hit test; cheap enough to run while a click is held.
    func overflowButton(at point: CGPoint) -> (isOverflowButton: Bool, isExpanded: Bool) {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.08)
        var hit: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit) == .success,
            let element = hit,
            let pid = processID(of: element),
            NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == Self.menuBarAgentBundleID,
            stringAttribute(element, kAXRoleAttribute as String) == (kAXButtonRole as String),
            children(of: element).isEmpty
        else {
            return (false, false)
        }
        let description = stringAttribute(element, kAXDescriptionAttribute as String)
        return (true, Self.isExpandedOverflowDescription(description))
    }

    /// Reads where MenuBarAgent draws the item owned by `pid` and the «
    /// overflow button.
    ///
    /// On macOS 27, MenuBarAgent draws every status item. An app's own window
    /// frames go stale, so positions are read from MenuBarAgent's AX tree:
    /// one container per item, each nesting the owning app's element.
    func menuBarGeometry(ownedBy pid: pid_t, minimumX: CGFloat, maximumX: CGFloat) -> MenuBarGeometry {
        var geometry = MenuBarGeometry()
        guard isTrusted else { return geometry }

        let agents = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
        for agent in agents {
            let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
            AXUIElementSetMessagingTimeout(agentElement, 0.3)
            guard let windows = attribute(agentElement, kAXWindowsAttribute as String) as? [AXUIElement] else {
                continue
            }

            for window in windows {
                var containers: [(frame: CGRect, owner: pid_t?)] = []
                var overflowFrames: [CGRect] = []
                var overflowExpanded = false

                for child in children(of: window) {
                    // Only the main display's menu bar strip is relevant.
                    guard
                        let frame = frame(of: child),
                        frame.minY < 60,
                        frame.maxX <= maximumX + 4
                    else { continue }
                    let nested = children(of: child)
                    let role = stringAttribute(child, kAXRoleAttribute as String)
                    if role == (kAXButtonRole as String) && nested.isEmpty {
                        if overflowFrames.isEmpty {
                            overflowExpanded = Self.isExpandedOverflowDescription(
                                stringAttribute(child, kAXDescriptionAttribute as String)
                            )
                        }
                        overflowFrames.append(frame)
                        continue
                    }
                    let owner = nested.compactMap(processID(of:)).first { $0 != agent.processIdentifier }
                        ?? processID(of: child)
                    containers.append((frame, owner))
                }

                if geometry.overflowButtonFrame == nil {
                    geometry.overflowButtonFrame = overflowFrames.first {
                        $0.minX >= minimumX - 8 && $0.width > 1 && $0.minY < 60
                    }
                    if geometry.overflowButtonFrame != nil {
                        geometry.overflowIsExpanded = overflowExpanded
                    }
                }

                if geometry.itemFrame == nil {
                    geometry.itemFrame = Self.drawnFrame(
                        ownedBy: pid,
                        containers: containers,
                        overflowFrames: overflowFrames,
                        minimumX: minimumX
                    )
                    if let itemFrame = geometry.itemFrame {
                        geometry.rightNeighborMinX = Self.rightNeighborMinX(
                            of: itemFrame,
                            ownedBy: pid,
                            containers: containers,
                            overflowFrames: overflowFrames
                        )
                    }
                }

                if geometry.itemFrame != nil, geometry.overflowButtonFrame != nil {
                    return geometry
                }
            }
        }
        return geometry
    }

    private static func drawnFrame(
        ownedBy pid: pid_t,
        containers: [(frame: CGRect, owner: pid_t?)],
        overflowFrames: [CGRect],
        minimumX: CGFloat
    ) -> CGRect? {
        for (index, container) in containers.enumerated() where container.owner == pid {
            let frame = container.frame
            // MenuBarAgent can place the first item a couple of points left
            // of the notch edge, so allow some slack.
            guard frame.minX >= minimumX - 8, frame.width > 1 else { continue }
            let overlapsOverflow = overflowFrames.contains { $0.intersection(frame).width > 4 }
            // A wide NBar item is the concealing item itself. If « is drawn
            // on top of it, the item is too wide for the space.
            if frame.width > 60 { return overlapsOverflow ? nil : frame }
            let overlapsOther = containers.enumerated().contains { otherIndex, other in
                otherIndex != index && other.frame.intersection(frame).width > 6
            }
            if !overlapsOverflow && !overlapsOther {
                return frame
            }
        }
        return nil
    }

    /// The nearest drawn item that starts at or right of NBar's right edge.
    /// Items stacked in the overflow overlap each other and are skipped.
    private static func rightNeighborMinX(
        of itemFrame: CGRect,
        ownedBy pid: pid_t,
        containers: [(frame: CGRect, owner: pid_t?)],
        overflowFrames: [CGRect]
    ) -> CGFloat? {
        containers.enumerated()
            .filter { index, container in
                let frame = container.frame
                guard container.owner != pid, frame.width > 1, frame.minX >= itemFrame.maxX - 6 else { return false }
                if overflowFrames.contains(where: { $0.intersection(frame).width > 4 }) { return false }
                return !containers.enumerated().contains { otherIndex, other in
                    otherIndex != index && other.frame.intersection(frame).width > 6
                }
            }
            .map { $0.element.frame.minX }
            .min()
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        guard
            let positionValue = attribute(element, kAXPositionAttribute as String),
            let sizeValue = attribute(element, kAXSizeAttribute as String),
            CFGetTypeID(positionValue) == AXValueGetTypeID(),
            CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else {
            return nil
        }
        // The type IDs were checked above, so these casts cannot fail.
        let positionAX = positionValue as! AXValue
        let sizeAX = sizeValue as! AXValue
        var position = CGPoint.zero
        var size = CGSize.zero
        guard
            AXValueGetValue(positionAX, .cgPoint, &position),
            AXValueGetValue(sizeAX, .cgSize, &size)
        else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }

    private func processID(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    func activateOwner(of item: StatusBarItem) -> Bool {
        guard let application = NSRunningApplication(processIdentifier: item.ownerPID) else {
            return false
        }
        return application.activate(options: [.activateAllWindows])
    }

    private func actionableDescendants(of root: AXUIElement, maximumDepth: Int) -> [AXUIElement] {
        var result: [AXUIElement] = []
        var queue: [(AXUIElement, Int)] = children(of: root).map { ($0, 1) }
        var index = 0

        while index < queue.count {
            let (element, depth) = queue[index]
            index += 1

            let role = stringAttribute(element, kAXRoleAttribute as String)
            let actions = actionNames(of: element)
            let canOpen = actions.contains(kAXPressAction as String)
                || actions.contains(kAXShowMenuAction as String)
            let isMenuItem = role == (kAXMenuBarItemRole as String)

            if canOpen || isMenuItem {
                result.append(element)
                continue
            }

            if depth < maximumDepth {
                queue.append(contentsOf: children(of: element).map { ($0, depth + 1) })
            }
        }
        return result
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        guard let value = attribute(element, kAXChildrenAttribute as String) else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name) else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        // The type ID was checked above, so this cast cannot fail.
        return (value as! AXUIElement)
    }

    private func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        guard let value = attribute(element, name) else { return nil }
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private func actionNames(of element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }
}
