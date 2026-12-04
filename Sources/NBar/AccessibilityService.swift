@preconcurrency import AppKit
@preconcurrency import ApplicationServices
import UniformTypeIdentifiers

final class AccessibilityService: @unchecked Sendable {
    private let lock = NSLock()
    private var elementsByID: [String: AXUIElement] = [:]
    /// Small copies of app icons. Full icons hold every size up to 1024
    /// pixels, which costs megabytes per app for a 22-point row.
    private var thumbnails: [String: NSImage] = [:]

    private func thumbnail(for application: NSRunningApplication, bundleIdentifier: String) -> NSImage {
        lock.lock()
        defer { lock.unlock() }
        if let cached = thumbnails[bundleIdentifier] { return cached }
        let source = application.icon ?? NSWorkspace.shared.icon(for: .application)
        let size = NSSize(width: 44, height: 44)
        let image = NSImage(size: NSSize(width: 22, height: 22))
        if let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            source.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            rep.size = NSSize(width: 22, height: 22)
            image.addRepresentation(rep)
        }
        thumbnails[bundleIdentifier] = image
        return image
    }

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
            let icon = thumbnail(for: application, bundleIdentifier: bundleIdentifier)
            var occurrenceByIdentity: [String: Int] = [:]

            for (itemIndex, element) in candidates.enumerated() {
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
                    icon: icon,
                    ownerItemIndex: itemIndex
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

    /// Opens an item's menu. A left click prefers `AXPress`; a right click
    /// prefers `AXShowMenu`, which some apps answer with a different menu,
    /// as they would for a right click on the icon itself.
    func press(_ item: StatusBarItem, preferringShowMenu: Bool = false) -> Bool {
        lock.lock()
        let element = elementsByID[item.id]
        lock.unlock()

        guard let element else { return false }
        AXUIElementSetMessagingTimeout(element, 0.3)

        let preferredActions = Self.actionOrder(preferringShowMenu: preferringShowMenu)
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

    static func actionOrder(preferringShowMenu: Bool) -> [String] {
        let press = kAXPressAction as String
        let showMenu = kAXShowMenuAction as String
        return preferringShowMenu ? [showMenu, press] : [press, showMenu]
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

    /// Width of the frontmost app's menus, measured from the left of the menu
    /// bar to the right edge of its last menu. Accessibility reports the menus
    /// on the primary display only; they are the same width on every display.
    func applicationMenusWidth() -> CGFloat? {
        guard isTrusted, let owner = NSWorkspace.shared.menuBarOwningApplication else { return nil }
        let app = AXUIElementCreateApplication(owner.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let bar = elementAttribute(app, kAXMenuBarAttribute as String), let barFrame = frame(of: bar) else {
            return nil
        }
        let maxX = children(of: bar).compactMap { frame(of: $0)?.maxX }.max()
        return maxX.map { $0 - barFrame.minX }
    }

    /// Reads what MenuBarAgent draws in the menu bar of the display whose
    /// bounds (global display coordinates) are `displayBounds`.
    ///
    /// On macOS 27, MenuBarAgent draws every status item. An app's own window
    /// frames go stale, so positions are read from MenuBarAgent's AX tree:
    /// one window per display, one container per item, each container
    /// nesting the owning app's element.
    func menuBarSnapshot(on displayBounds: CGRect) -> MenuBarSnapshot {
        guard isTrusted else { return MenuBarSnapshot() }

        for agent in NSRunningApplication.runningApplications(withBundleIdentifier: Self.menuBarAgentBundleID) {
            let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
            AXUIElementSetMessagingTimeout(agentElement, 0.3)
            guard let windows = attribute(agentElement, kAXWindowsAttribute as String) as? [AXUIElement] else {
                continue
            }

            // MenuBarAgent keeps a window per display and per Space; any one
            // on the right display has the same layout.
            for window in windows {
                var raw: [(owner: pid_t?, frame: CGRect)] = []
                var overflowFrames: [CGRect] = []
                var overflowExpanded = false

                for child in children(of: window) {
                    guard let frame = frame(of: child), MenuBarSnapshot.isInMenuBarStrip(frame, of: displayBounds) else {
                        continue
                    }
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
                    raw.append((owner == agent.processIdentifier ? nil : owner, frame))
                }

                if !raw.isEmpty {
                    return MenuBarSnapshot(raw: raw, overflowFrames: overflowFrames, overflowIsExpanded: overflowExpanded)
                }
            }
        }
        return MenuBarSnapshot()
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
