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
