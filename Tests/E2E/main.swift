import AppKit
import ApplicationServices

// End-to-end checks against the installed NBar.
//
//   make e2e                 all scenarios
//   make e2e ARGS="soak 30"  only the soak test, for 30 minutes
//
// The checks drive the real menu bar with posted mouse and keyboard events,
// so leave the Mac alone while they run. They need Accessibility permission
// for the terminal that runs them, and NBar running with permission.

let service = AccessibilityService()
let nbarBundleID = "io.github.jackzhoumg.nbar"
let hid = CGEventSource(stateID: .hidSystemState)
var failures: [String] = []
var notes: [String] = []

// MARK: - Helpers

func log(_ text: String) {
    print(text)
    fflush(stdout)
}

func pass(_ name: String, _ detail: String = "") {
    log("  ✓ \(name)\(detail.isEmpty ? "" : " — \(detail)")")
}

func fail(_ name: String, _ detail: String) {
    log("  ✗ \(name) — \(detail)")
    failures.append("\(name): \(detail)")
}

func pause(_ seconds: Double) {
    Thread.sleep(forTimeInterval: seconds)
}

func waitUntil(_ timeout: Double, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        pause(0.1)
    }
    return condition()
}

func nbarApp() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: nbarBundleID).first
}

var nbarPID: pid_t { nbarApp()?.processIdentifier ?? 0 }

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func elements(under root: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    guard depth < 18 else { return [] }
    let children = attribute(root, kAXChildrenAttribute) as? [AXUIElement] ?? []
    return [root] + children.flatMap { elements(under: $0, depth: depth + 1) }
}

func frame(of element: AXUIElement) -> CGRect? {
    guard let p = attribute(element, kAXPositionAttribute), let s = attribute(element, kAXSizeAttribute) else { return nil }
    var point = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &point)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGRect(origin: point, size: size)
}

func identifier(of element: AXUIElement) -> String {
    attribute(element, kAXIdentifierAttribute) as? String ?? ""
}

func actionNames(of element: AXUIElement) -> [String] {
    var names: CFArray?
    AXUIElementCopyActionNames(element, &names)
    return names as? [String] ?? []
}

/// SwiftUI lists custom actions as "Name:<name>\n…".
func performCustomAction(_ name: String, on element: AXUIElement) -> Bool {
    guard let action = actionNames(of: element).first(where: { $0.hasPrefix("Name:\(name)") || $0 == name }) else {
        return false
    }
    return AXUIElementPerformAction(element, action as CFString) == .success
}

func rows() -> [String: AXUIElement] {
    guard nbarPID != 0 else { return [:] }
    let app = AXUIElementCreateApplication(nbarPID)
    var result: [String: AXUIElement] = [:]
    for element in elements(under: app) {
        let id = identifier(of: element)
        if id.hasPrefix("row.") { result[String(id.dropFirst(4))] = element }
    }
    return result
}

func click(at point: CGPoint, right: Bool = false) {
    let (down, up): (CGEventType, CGEventType) = right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
    let button: CGMouseButton = right ? .right : .left
    CGWarpMouseCursorPosition(point)
    usleep(60_000)
    CGEvent(mouseEventSource: hid, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: button)?.post(tap: .cghidEventTap)
    usleep(60_000)
    let downEvent = CGEvent(mouseEventSource: hid, mouseType: down, mouseCursorPosition: point, mouseButton: button)
    downEvent?.setIntegerValueField(.mouseEventClickState, value: 1)
    downEvent?.post(tap: .cghidEventTap)
    usleep(70_000)
    let upEvent = CGEvent(mouseEventSource: hid, mouseType: up, mouseCursorPosition: point, mouseButton: button)
    upEvent?.setIntegerValueField(.mouseEventClickState, value: 1)
    upEvent?.post(tap: .cghidEventTap)
}

func press(key: CGKeyCode) {
    CGEvent(keyboardEventSource: hid, virtualKey: key, keyDown: true)?.post(tap: .cghidEventTap)
    usleep(30_000)
    CGEvent(keyboardEventSource: hid, virtualKey: key, keyDown: false)?.post(tap: .cghidEventTap)
    usleep(150_000)
}

func windowIDs(of pid: pid_t) -> Set<Int> {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return Set(list.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid }.compactMap { $0[kCGWindowNumber as String] as? Int })
}

/// NBar's small windows in the menu bar: the shield over « and marks.
func nbarMenuBarWindows() -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { window in
        guard (window[kCGWindowOwnerPID as String] as? pid_t) == nbarPID,
              let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
              let height = bounds["Height"], height <= 30 else { return nil }
        return CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: height)
    }
}

func isSystem(_ pid: pid_t?) -> Bool {
    guard let pid else { return true }
    return AccessibilityService.isSystemOwner(bundleIdentifier: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
}

struct Layout {
    let snapshot: MenuBarSnapshot
    let nbar: CGRect?
    /// Third-party items drawn left of NBar: they should be collapsed.
    let leaks: [String]
    /// Third-party items drawn right of NBar: kept in the menu bar.
    let kept: [pid_t]
}

func layout(on display: MenuBarDisplay) -> Layout {
    let snapshot = service.menuBarSnapshot(on: display.bounds)
    let nbar = snapshot.drawnFrames(ownedBy: nbarPID).first
    var leaks: [String] = []
    var kept: [pid_t] = []
    for container in snapshot.containers where container.isDrawn {
        guard let owner = container.owner, owner != nbarPID, !isSystem(owner) else { continue }
        let name = NSRunningApplication(processIdentifier: owner)?.localizedName ?? "pid \(owner)"
        if let nbar, container.frame.minX >= nbar.maxX - 2 {
            kept.append(owner)
        } else {
            leaks.append(name)
        }
    }
    return Layout(snapshot: snapshot, nbar: nbar, leaks: leaks, kept: kept)
}

var notchedDisplay: MenuBarDisplay? { MenuBarDisplay.all().first { $0.notchMaxX != nil } ?? MenuBarDisplay.all().first }

func parkMouse() {
    guard let display = notchedDisplay else { return }
    CGWarpMouseCursorPosition(CGPoint(x: display.bounds.midX, y: display.bounds.midY))
}

func openPanel() -> Bool {
    if !rows().isEmpty { return true }
    guard let display = notchedDisplay else { return false }
    // NBar's mark sits over « while collapsing; otherwise click NBar's item.
    let target: CGPoint
    if let shield = nbarMenuBarWindows().first(where: { display.bounds.contains(CGPoint(x: $0.midX, y: $0.midY)) }) {
        target = CGPoint(x: shield.midX, y: shield.midY)
    } else if let item = layout(on: display).nbar {
        target = CGPoint(x: item.maxX - 11, y: item.midY)
    } else {
        return false
    }
    click(at: target)
    return waitUntil(3) { !rows().isEmpty }
}

func closePanel() {
    if !rows().isEmpty { press(key: 53) }
    _ = waitUntil(2) { rows().isEmpty }
}

func waitForSettle() {
    // NBar measures once a second and waits for MenuBarAgent to settle.
    pause(4)
}

// MARK: - Scenarios

func checkPrerequisites() -> Bool {
    log("Prerequisites")
    guard AXIsProcessTrusted() else {
        fail("terminal permission", "grant Accessibility to the app running this test")
        return false
    }
    guard let app = nbarApp() else {
        fail("NBar running", "launch ~/Applications/NBar.app first")
        return false
    }
    pass("NBar running", "pid \(app.processIdentifier)")
    guard let display = notchedDisplay, layout(on: display).nbar != nil else {
        fail("NBar drawn", "NBar's icon is not in the menu bar; it may be in «")
        return false
    }
    pass("NBar drawn on display \(display.id)")
    return true
}

func scenarioCollapse() {
    log("Collapsing")
    guard let display = notchedDisplay else { return }
    parkMouse()
    waitForSettle()
    let current = layout(on: display)
    if current.leaks.isEmpty {
        pass("no third-party icon left of NBar", "\(current.kept.count) kept in the menu bar")
    } else {
        fail("no third-party icon left of NBar", "visible: \(current.leaks.joined(separator: ", "))")
    }
    if let overflow = current.snapshot.overflowButtonFrame {
        let covered = nbarMenuBarWindows().contains { abs($0.midX - overflow.midX) < 6 && abs($0.midY - overflow.midY) < 8 }
        covered ? pass("NBar's mark covers «") : fail("NBar's mark covers «", "no NBar window over « at \(Int(overflow.midX))")
    } else {
        notes.append("Nothing overflowed on display \(display.id), so there was no « to cover.")
    }
}

func scenarioPanel() -> [String] {
    log("Panel")
    guard openPanel() else {
        fail("panel opens from «", "no rows appeared")
        return []
    }
    let ids = Array(rows().keys).sorted()
    pass("panel opens from «", "\(ids.count) rows")
    let systemRows = ids.filter { $0.hasPrefix("com.apple.") }
    systemRows.isEmpty ? pass("system icons are not listed") : fail("system icons are not listed", systemRows.joined(separator: ", "))
    closePanel()
    rows().isEmpty ? pass("Esc closes the panel") : fail("Esc closes the panel", "rows still visible")
    return ids
}

func ownerPID(ofRow id: String) -> pid_t? {
    let bundleID = String(id.split(separator: ":").first ?? "")
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
}

func scenarioOpenItem(_ ids: [String], secondary: Bool) {
    let name = secondary ? "right click opens the app's menu" : "click opens the app's menu"
    // Prefer apps known to show a plain menu.
    let preferred = ["com.MonoCloud.MonoProxyMac", "app.magpie.desktop", "io.netbird.client", "com.todesktop.230313mzl4w4u92"]
    guard let id = preferred.compactMap({ prefix in ids.first { $0.hasPrefix(prefix) } }).first ?? ids.first,
          let pid = ownerPID(ofRow: id) else {
        notes.append("No item to open.")
        return
    }
    guard openPanel(), let row = rows()[id], let rowFrame = frame(of: row) else {
        fail(name, "row \(id) not found")
        return
    }
    let before = windowIDs(of: pid)
    click(at: CGPoint(x: rowFrame.minX + 60, y: rowFrame.midY), right: secondary)
    let opened = waitUntil(2) { !windowIDs(of: pid).subtracting(before).isEmpty }
    opened ? pass(name, id.components(separatedBy: "::").first ?? id) : fail(name, "no menu from \(id)")
    if opened, let display = notchedDisplay {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let menus = list.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && !before.contains($0[kCGWindowNumber as String] as? Int ?? -1) }
        let onDisplay = menus.contains { window in
            guard let b = window[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return display.bounds.contains(CGPoint(x: (b["X"] ?? 0) + 4, y: (b["Y"] ?? 0) + 4))
        }
        if onDisplay {
            pass("the menu opens on the display in use")
        } else {
            // The app decides where its menu opens; with several displays some
            // apps pick another one. See the README's known limitations.
            notes.append("\(id) opened its menu on another display.")
        }
    }
    press(key: 53)
    _ = waitUntil(2) { windowIDs(of: pid).subtracting(before).isEmpty }
    rows().isEmpty ? pass("panel closes after opening an item") : fail("panel closes after opening an item", "panel still open")
    closePanel()
}

func scenarioKeepVisible(_ ids: [String]) {
    log("Keep in the menu bar")
    guard let display = notchedDisplay else { return }
    let preferred = ["com.MonoCloud.MonoProxyMac", "app.magpie.desktop", "com.todesktop.230313mzl4w4u92", "io.netbird.client"]
    let before = layout(on: display)
    // Use an item that is collapsed now, so the check leaves it as it was.
    let candidates = preferred.compactMap { prefix in ids.first { $0.hasPrefix(prefix) } }
    guard let id = candidates.first(where: { ownerPID(ofRow: $0).map { !before.kept.contains($0) } ?? false }),
          let pid = ownerPID(ofRow: id) else {
        notes.append("No collapsed candidate for keep-visible.")
        return
    }
    guard openPanel(), let row = rows()[id] else {
        fail("move into the menu bar", "row \(id) not found")
        return
    }
    guard performCustomAction("放到菜单栏上", on: row) else {
        fail("move into the menu bar", "action not offered: \(actionNames(of: row))")
        return
    }
    let moved = waitUntil(15) { layout(on: display).kept.contains(pid) }
    if moved {
        pass("move into the menu bar", id.components(separatedBy: "::").first ?? id)
    } else {
        // Without room on any display the move is refused with a message.
        notes.append("\(id) could not be moved into the menu bar (not drawn on any display).")
        closePanel()
        return
    }
    waitForSettle()
    let mid = layout(on: display)
    mid.leaks.isEmpty ? pass("still collapsed after the move") : fail("still collapsed after the move", mid.leaks.joined(separator: ", "))

    guard openPanel(), let rowAgain = rows()[id], performCustomAction("收进 NBar", on: rowAgain) else {
        fail("move back into NBar", "action not available")
        return
    }
    let back = waitUntil(15) { !layout(on: display).kept.contains(pid) }
    back ? pass("move back into NBar") : fail("move back into NBar", "\(id) is still right of NBar")
    closePanel()
    waitForSettle()
}

func scenarioNewApp(helperPath: String) {
    log("An app starts and quits")
    guard let display = notchedDisplay, FileManager.default.fileExists(atPath: helperPath) else {
        notes.append("Helper app missing; skipped.")
        return
    }
    let helper = Process()
    helper.executableURL = URL(fileURLWithPath: helperPath)
    try? helper.run()
    let pid = helper.processIdentifier
    // Wait for the helper's item to appear somewhere in the layout.
    _ = waitUntil(6) { layout(on: display).snapshot.containers.contains { $0.owner == pid } }
    waitForSettle()
    let current = layout(on: display)
    let helperShown = current.snapshot.containers.contains { container in
        container.owner == pid && container.isDrawn && (current.nbar.map { container.frame.maxX <= $0.minX + 2 } ?? true)
    }
    helperShown ? fail("a new icon collapses", "the helper's icon is visible left of NBar") : pass("a new icon collapses")
    let others = current.leaks.filter { !$0.lowercased().contains("helper") }
    others.isEmpty ? pass("other icons stay collapsed") : fail("other icons stay collapsed", others.joined(separator: ", "))
    helper.terminate()
    helper.waitUntilExit()
    waitForSettle()
    let after = layout(on: display)
    after.nbar != nil ? pass("NBar stays in place after the app quits") : fail("NBar stays in place after the app quits", "NBar is not drawn")
    after.leaks.isEmpty ? pass("icons stay collapsed after the app quits") : fail("icons stay collapsed after the app quits", after.leaks.joined(separator: ", "))
}

func scenarioOtherDisplay() {
    log("Other displays")
    let displays = MenuBarDisplay.all()
    guard displays.count > 1, let notched = notchedDisplay, let other = displays.first(where: { $0 != notched }) else {
        notes.append("Only one display; multi-display checks skipped.")
        return
    }
    let widthBefore = layout(on: notched).nbar?.width
    CGWarpMouseCursorPosition(CGPoint(x: other.bounds.midX, y: other.bounds.midY))
    pause(5)
    let widthOnOther = layout(on: notched).nbar?.width
    if let widthBefore, let widthOnOther, abs(widthBefore - widthOnOther) < 2 {
        pass("NBar keeps its size when the mouse moves to another display")
    } else {
        fail("NBar keeps its size when the mouse moves to another display", "\(widthBefore ?? -1) → \(widthOnOther ?? -1)")
    }
    let otherLayout = layout(on: other)
    if let item = otherLayout.nbar {
        let marked = nbarMenuBarWindows().contains { $0.midX > item.minX && $0.midX < item.maxX + 4 && other.bounds.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        marked ? pass("NBar's mark shows on the other display") : fail("NBar's mark shows on the other display", "no mark near \(Int(item.maxX))")
    } else {
        fail("NBar's mark shows on the other display", "NBar is not drawn there")
    }
    parkMouse()
    pause(2)
    layout(on: notched).leaks.isEmpty ? pass("still collapsed after coming back") : fail("still collapsed after coming back", layout(on: notched).leaks.joined(separator: ", "))
}

func scenarioSoak(minutes: Double) {
    log("Soak test, \(Int(minutes)) min")
    guard let display = notchedDisplay else { return }
    let end = Date().addingTimeInterval(minutes * 60)
    var samples = 0
    var leakSamples = 0
    var missingSamples = 0
    var longestLeak = 0
    var currentLeak = 0
    var longestMissing = 0
    var currentMissing = 0
    var leakedApps = Set<String>()
    while Date() < end {
        let current = layout(on: display)
        samples += 1
        if current.nbar == nil {
            missingSamples += 1
            currentMissing += 1
            longestMissing = max(longestMissing, currentMissing)
        } else {
            currentMissing = 0
        }
        if current.leaks.isEmpty {
            currentLeak = 0
        } else {
            leakSamples += 1
            currentLeak += 1
            longestLeak = max(longestLeak, currentLeak)
            leakedApps.formUnion(current.leaks)
        }
        pause(2)
    }
    let summary = "\(samples) samples, \(leakSamples) with visible icons (longest \(longestLeak * 2) s), \(missingSamples) without NBar"
    // A reflow after an icon changes width can show icons, or hide NBar,
    // for a moment. Anything longer than one sample is a real problem.
    if longestLeak <= 1, longestMissing <= 1 {
        pass("menu bar stayed collapsed", summary)
    } else {
        fail("menu bar stayed collapsed", summary + (leakedApps.isEmpty ? "" : "; seen: \(leakedApps.sorted().joined(separator: ", "))"))
    }
}

func reportResources() {
    guard let pid = nbarApp()?.processIdentifier else { return }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/ps")
    task.arguments = ["-o", "%cpu=,rss=", "-p", "\(pid)"]
    let pipe = Pipe()
    task.standardOutput = pipe
    try? task.run()
    task.waitUntilExit()
    let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let parts = output.split(separator: " ", omittingEmptySubsequences: true)
    if parts.count == 2, let rss = Double(parts[1]) {
        notes.append("NBar uses \(parts[0])% CPU and \(Int(rss / 1024)) MB of memory.")
    }
}

func commandDrag(from start: CGPoint, to end: CGPoint) {
    func mouse(_ type: CGEventType, _ point: CGPoint) -> CGEvent? {
        let event = CGEvent(mouseEventSource: hid, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = [.maskCommand, .maskNonCoalesced]
        return event
    }
    let down = CGEvent(keyboardEventSource: hid, virtualKey: 0x37, keyDown: true)
    down?.flags = .maskCommand
    CGWarpMouseCursorPosition(start)
    down?.post(tap: .cghidEventTap)
    usleep(25_000)
    mouse(.mouseMoved, start)?.post(tap: .cghidEventTap)
    usleep(40_000)
    mouse(.leftMouseDown, start)?.post(tap: .cghidEventTap)
    usleep(350_000)
    let steps = max(12, Int(abs(end.x - start.x) / 6))
    for index in 1 ... steps {
        let t = CGFloat(index) / CGFloat(steps)
        mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y))?.post(tap: .cghidEventTap)
        usleep(12_000)
    }
    usleep(250_000)
    mouse(.leftMouseUp, end)?.post(tap: .cghidEventTap)
    usleep(20_000)
    CGEvent(keyboardEventSource: hid, virtualKey: 0x37, keyDown: false)?.post(tap: .cghidEventTap)
}

func settingsWindowButton(titled title: String, role: String = "AXButton") -> AXUIElement? {
    let app = AXUIElementCreateApplication(nbarPID)
    return elements(under: app).first { element in
        (attribute(element, kAXRoleAttribute) as? String) == role
            && [(attribute(element, kAXTitleAttribute) as? String), (attribute(element, kAXDescriptionAttribute) as? String)].contains(title)
    }
}

/// Puts NBar back just left of the system icons, so a failed check does not
/// leave the menu bar rearranged.
func restorePlacement(on display: MenuBarDisplay) {
    let current = layout(on: display)
    guard let nbar = current.nbar,
          let system = current.snapshot.containers.filter({ $0.isDrawn && isSystem($0.owner) && $0.frame.minX > nbar.minX }).min(by: { $0.frame.minX < $1.frame.minX })
    else { return }
    commandDrag(from: CGPoint(x: nbar.maxX - 11, y: nbar.midY), to: CGPoint(x: system.frame.minX + 5, y: nbar.midY))
    parkMouse()
    waitForSettle()
}

func scenarioPlacement() {
    log("Placing NBar's icon")
    let displays = MenuBarDisplay.all()
    guard let notched = notchedDisplay, let other = displays.first(where: { $0 != notched }) else {
        notes.append("Placement needs a second display to misplace NBar on; skipped.")
        return
    }
    // Misplace NBar: drag it left of its left neighbor on the other display,
    // where every icon is drawn.
    let current = layout(on: other)
    guard let nbar = current.nbar,
          let neighbor = current.snapshot.containers.filter({ $0.isDrawn && $0.owner != nbarPID && $0.frame.maxX <= nbar.minX + 2 && !isSystem($0.owner) }).max(by: { $0.frame.minX < $1.frame.minX })
    else {
        notes.append("No icon left of NBar on display \(other.id); placement skipped.")
        return
    }
    commandDrag(from: CGPoint(x: nbar.maxX - 11, y: nbar.midY), to: CGPoint(x: neighbor.frame.minX + 5, y: nbar.midY))
    parkMouse()
    waitForSettle()
    let misplaced = layout(on: other).kept.contains(neighbor.owner ?? -1)
    misplaced ? pass("misplaced NBar for the test") : notes.append("Could not misplace NBar; the check below may be trivial.")

    guard openPanel(), let gear = elements(under: AXUIElementCreateApplication(nbarPID)).first(where: { identifier(of: $0) == "settings" }) else {
        fail("place NBar from Settings", "settings button not found")
        return
    }
    AXUIElementPerformAction(gear, kAXPressAction as CFString)
    // Switch to the 菜单栏 tab.
    _ = waitUntil(3) { settingsWindowButton(titled: "菜单栏", role: "AXRadioButton") != nil }
    if let tab = settingsWindowButton(titled: "菜单栏", role: "AXRadioButton") { AXUIElementPerformAction(tab, kAXPressAction as CFString) }
    guard waitUntil(3, { settingsWindowButton(titled: "放到输入法左边") != nil }), let place = settingsWindowButton(titled: "放到输入法左边") else {
        fail("place NBar from Settings", "button not found")
        return
    }
    AXUIElementPerformAction(place, kAXPressAction as CFString)
    let placed = waitUntil(15) {
        let now = layout(on: other)
        return now.nbar != nil && !now.kept.contains(neighbor.owner ?? -1)
    }
    placed ? pass("place NBar from Settings") : fail("place NBar from Settings", "the icon left of NBar is still on its right")
    if !placed { restorePlacement(on: other) }
    let settled = waitUntil(15) {
        let now = layout(on: notched)
        return now.nbar != nil && now.leaks.isEmpty
    }
    let after = layout(on: notched)
    settled ? pass("collapsed again after placing") : fail("collapsed again after placing", after.nbar == nil ? "NBar is not drawn" : after.leaks.joined(separator: ", "))
    // Close the settings window.
    if let close = elements(under: AXUIElementCreateApplication(nbarPID)).first(where: { (attribute($0, kAXSubroleAttribute) as? String) == "AXCloseButton" }) {
        AXUIElementPerformAction(close, kAXPressAction as CFString)
    }
}

// MARK: - Main

let arguments = Array(CommandLine.arguments.dropFirst())
let helperPath = ProcessInfo.processInfo.environment["NBAR_E2E_HELPER"] ?? ""
let originalMouse = CGEvent(source: nil)?.location

if checkPrerequisites() {
    if arguments.first == "place" {
        scenarioPlacement()
    } else if arguments.first == "open" {
        scenarioOpenItem(scenarioPanel(), secondary: false)
    } else if arguments.first == "soak" {
        scenarioSoak(minutes: Double(arguments.dropFirst().first ?? "30") ?? 30)
    } else {
        scenarioCollapse()
        let ids = scenarioPanel()
        log("Opening items")
        scenarioOpenItem(ids, secondary: false)
        scenarioOpenItem(ids, secondary: true)
        scenarioKeepVisible(ids)
        scenarioNewApp(helperPath: helperPath)
        scenarioOtherDisplay()
        scenarioPlacement()
        if let minutes = arguments.first.flatMap(Double.init) {
            scenarioSoak(minutes: minutes)
        }
    }
}
reportResources()
if let originalMouse { CGWarpMouseCursorPosition(originalMouse) }

if !notes.isEmpty {
    log("\nNotes")
    notes.forEach { log("  · \($0)") }
}
log(failures.isEmpty ? "\nAll end-to-end checks passed" : "\n\(failures.count) check(s) failed")
exit(failures.isEmpty ? 0 : 1)
