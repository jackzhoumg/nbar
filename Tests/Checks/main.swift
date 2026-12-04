import AppKit

// Logic checks for NBar. Compiled together with the app sources by
// `make check`, so they run without XCTest (unavailable with only the
// Command Line Tools installed).

var failures = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() {
        print("  ✓ \(message)")
    } else {
        print("  ✗ \(message)")
        failures += 1
    }
}

print("Status item presentation")
check(
    StatusItemPresentation.label(title: "Connected", description: "Surge menu", help: nil, ownerName: "Surge") == "Connected",
    "uses the item's own title first"
)
check(
    StatusItemPresentation.label(title: nil, description: "menu extra", help: nil, ownerName: "Docker Desktop") == "Docker Desktop",
    "ignores generic accessibility labels"
)
check(
    StatusItemPresentation.subtitle(value: nil, help: nil, label: "Connected", ownerName: "VPN") == "VPN",
    "falls back to the app name"
)

print("Search")
let item = StatusBarItem(
    id: "surge",
    ownerPID: 1,
    bundleIdentifier: "com.example.surge",
    ownerName: "Surge",
    title: "Surge",
    subtitle: "香港节点已连接",
    icon: NSImage(size: NSSize(width: 16, height: 16))
)
check(item.matches("surge"), "matches the app name, ignoring case")
check(item.matches("香港"), "matches the status line")
check(!item.matches("Docker"), "excludes other apps")

print("Opening items")
check(AccessibilityService.actionResultWasSuccessful(.success), "a successful press stops the fallback")
check(
    AccessibilityService.actionResultWasSuccessful(.cannotComplete),
    "a press whose menu is already tracking counts as success"
)
check(!AccessibilityService.actionResultWasSuccessful(.actionUnsupported), "an unsupported press falls back")

print("System items stay in the menu bar")
check(
    ["com.apple.MenuBarAgent", "com.apple.TextInputMenuAgent", "com.apple.systemuiserver"]
        .allSatisfy { AccessibilityService.isSystemOwner(bundleIdentifier: $0) },
    "battery, input source and Control Center are excluded"
)
check(
    !AccessibilityService.isSystemOwner(bundleIdentifier: "com.tencent.xinWeChat")
        && !AccessibilityService.isSystemOwner(bundleIdentifier: nil),
    "third-party apps are listed"
)

print("Overflow button")
check(AccessibilityService.isExpandedOverflowDescription("Hide Menu Bar Items"), "detects the expanded overflow")
check(AccessibilityService.isExpandedOverflowDescription("隐藏菜单栏项目"), "detects the expanded overflow in Chinese")
check(!AccessibilityService.isExpandedOverflowDescription("Show Hidden Menu Bar Items"), "detects the collapsed overflow")
check(!AccessibilityService.isExpandedOverflowDescription(nil), "treats a missing label as collapsed")

print("Reading a display's menu bar")
// Laid out like the built-in display on a 14-inch MacBook Pro: two items
// stacked in the overflow, «, then NBar, then the input source.
let nbarPID: pid_t = 100
let layout = MenuBarSnapshot(
    raw: [
        (owner: 1, frame: CGRect(x: 856, y: 0, width: 38, height: 33)),
        (owner: 2, frame: CGRect(x: 858, y: 0, width: 36, height: 33)),
        (owner: nbarPID, frame: CGRect(x: 902, y: 0, width: 146, height: 33)),
        (owner: 3, frame: CGRect(x: 1048, y: 0, width: 116, height: 33))
    ],
    overflowFrames: [CGRect(x: 877, y: 1, width: 17.5, height: 31)],
    overflowIsExpanded: false
)
check(layout.drawnFrames(ownedBy: 1).isEmpty && layout.drawnFrames(ownedBy: 2).isEmpty, "stacked items in the overflow are not drawn")
check(layout.drawnFrame(ownedBy: nbarPID, minimumX: 848)?.minX == 902, "finds NBar's widened item")
check(
    layout.rightNeighborMinX(of: CGRect(x: 902, y: 0, width: 146, height: 33), excluding: nbarPID) == 1048,
    "finds the item right of NBar"
)
check(
    layout.isShownRightOf(CGRect(x: 902, y: 0, width: 146, height: 33), itemAt: 0, ownedBy: 3),
    "an item right of NBar stays visible"
)
check(
    !layout.isShownRightOf(CGRect(x: 902, y: 0, width: 146, height: 33), itemAt: 0, ownedBy: 1),
    "an item left of NBar is collapsed"
)
let external = CGRect(x: 1512, y: -418, width: 2560, height: 1440)
check(MenuBarSnapshot.isInMenuBarStrip(CGRect(x: 3462, y: -418, width: 146, height: 30), of: external), "accepts items on an external display's menu bar")
check(
    !MenuBarSnapshot.isInMenuBarStrip(CGRect(x: 902, y: 0, width: 146, height: 33), of: external),
    "ignores items on another display"
)

print("Displays")
let builtIn = MenuBarDisplay(id: 1, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), notchMaxX: 848.5)
let monitor = MenuBarDisplay(id: 2, bounds: external, notchMaxX: nil)
check(builtIn.statusAreaMinX(appMenusWidth: 569) == 848.5, "a notched display's status area starts at the notch")
check(monitor.statusAreaMinX(appMenusWidth: 569) == 1512 + 569 + 12, "an external display's status area starts after the app menus")
check(monitor.menuBarStrip.contains(CGPoint(x: 3000, y: -410)), "the menu bar strip follows the display")

print("Right click")
check(AccessibilityService.actionOrder(preferringShowMenu: false).first == "AXPress", "a left click presses the item")
check(AccessibilityService.actionOrder(preferringShowMenu: true).first == "AXShowMenu", "a right click asks for the item's menu")

print("Collapsed without widening")
// Icons kept right of NBar fill the bar; everything left is in the overflow.
let crowded = MenuBarSnapshot(
    raw: [
        (owner: 1, frame: CGRect(x: 856, y: 0, width: 38, height: 33)),
        (owner: 2, frame: CGRect(x: 858, y: 0, width: 36, height: 33)),
        (owner: nbarPID, frame: CGRect(x: 911.5, y: 0, width: 38, height: 33)),
        (owner: 4, frame: CGRect(x: 949.5, y: 0, width: 34, height: 33))
    ],
    overflowFrames: [CGRect(x: 886.5, y: 1, width: 17.5, height: 31)],
    overflowIsExpanded: false
)
check(
    MenuBarHider.everythingLeftIsCollapsed(crowded, nbar: CGRect(x: 911.5, y: 0, width: 38, height: 33), pid: nbarPID),
    "counts as collapsed when « exists and nothing is drawn left of NBar"
)
let leaking = MenuBarSnapshot(
    raw: [
        (owner: 1, frame: CGRect(x: 900, y: 0, width: 38, height: 33)),
        (owner: nbarPID, frame: CGRect(x: 940, y: 0, width: 38, height: 33))
    ],
    overflowFrames: [CGRect(x: 870, y: 1, width: 17.5, height: 31)],
    overflowIsExpanded: false
)
check(
    !MenuBarHider.everythingLeftIsCollapsed(leaking, nbar: CGRect(x: 940, y: 0, width: 38, height: 33), pid: nbarPID),
    "an icon drawn left of NBar is not collapsed"
)

print("Collapsing never runs away")
check(
    MenuBarHider.targetLength(rightEdgeX: 1028, boundaryX: 848, regionWidth: 664) == 116,
    "measures to the right neighbor"
)
check(
    MenuBarHider.targetLength(rightEdgeX: 2190, boundaryX: 848, regionWidth: 664) == 600,
    "is capped at the region right of the notch (the 1278-point bug)"
)
check(MenuBarHider.maximumLength(regionWidth: 664) == 600, "the cap leaves room for «")

print("Collapsing geometry")
check(MenuBarHider.concealingLength(itemMaxX: 1146, boundaryX: 848) == 234, "fills the space right of the notch")
check(MenuBarHider.concealingLength(itemMaxX: 1028, boundaryX: 848) == 116, "matches the width measured on a 14-inch MacBook Pro")
check(MenuBarHider.concealingLength(itemMaxX: 890, boundaryX: 848) == nil, "does nothing when there is no room")
check(
    MenuBarHider.cocoaFrame(fromAX: CGRect(x: 870, y: 0, width: 18, height: 33), primaryScreenHeight: 982)
        == CGRect(x: 870, y: 949, width: 18, height: 33),
    "converts AX frames to screen frames"
)
let roundTrip = MenuBarHider.cocoaFrame(
    fromAX: MenuBarHider.cocoaFrame(fromAX: CGRect(x: 10, y: 4, width: 32, height: 24), primaryScreenHeight: 982),
    primaryScreenHeight: 982
)
check(roundTrip == CGRect(x: 10, y: 4, width: 32, height: 24), "the conversion is its own inverse")

if failures > 0 {
    print("\n\(failures) check(s) failed")
    exit(1)
}
print("\nAll checks passed")
