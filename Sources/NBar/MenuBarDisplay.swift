import AppKit

/// A display with a menu bar, in global display coordinates (origin at the
/// top left of the primary display), which is what Accessibility and
/// CoreGraphics events use.
struct MenuBarDisplay: Equatable, Sendable {
    let id: CGDirectDisplayID
    let bounds: CGRect
    /// The right edge of the notch, when the display has one.
    let notchMaxX: CGFloat?

    /// Height of the primary display, for converting to Cocoa coordinates.
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func all() -> [MenuBarDisplay] {
        NSScreen.screens.compactMap(MenuBarDisplay.init(screen:))
    }

    /// The display under a point in global display coordinates.
    static func containing(_ point: CGPoint) -> MenuBarDisplay? {
        all().first { $0.bounds.contains(point) }
    }

    /// The display the mouse is on.
    static func underMouse() -> MenuBarDisplay? {
        // NSEvent reports the mouse in Cocoa coordinates.
        let mouse = NSEvent.mouseLocation
        return containing(CGPoint(x: mouse.x, y: primaryHeight - mouse.y))
    }

    init?(screen: NSScreen) {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        id = CGDirectDisplayID(number.uint32Value)
        bounds = CGDisplayBounds(id)
        // Cocoa and global display coordinates share the x axis.
        notchMaxX = screen.auxiliaryTopRightArea?.minX
    }

    init(id: CGDirectDisplayID, bounds: CGRect, notchMaxX: CGFloat?) {
        self.id = id
        self.bounds = bounds
        self.notchMaxX = notchMaxX
    }

    var screen: NSScreen? {
        NSScreen.screens.first { MenuBarDisplay(screen: $0)?.id == id }
    }

    /// The menu bar strip, about as tall as the tallest menu bar.
    var menuBarStrip: CGRect {
        CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: 40)
    }

    /// The leftmost x that status items may use without covering the
    /// application's own menus.
    ///
    /// On a notched display, status items live right of the notch. On other
    /// displays they run up to the application menus. `appMenusWidth` is the
    /// width of the frontmost app's menus, which are the same on every display.
    func statusAreaMinX(appMenusWidth: CGFloat?) -> CGFloat {
        if let notchMaxX { return notchMaxX }
        let menus = appMenusWidth ?? bounds.width * 0.4
        return bounds.minX + menus + 12
    }
}
