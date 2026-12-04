import CoreGraphics

/// What MenuBarAgent draws on one display's menu bar, in global display
/// coordinates (origin at the top left of the primary display).
///
/// On macOS 27 every display has its own MenuBarAgent window, and each lays
/// out the same status items independently. Items that do not fit are moved
/// into the overflow and stacked on top of each other at the « button.
///
/// This type only holds data and geometry rules, so it can be checked
/// without Accessibility access.
struct MenuBarSnapshot: Sendable, Equatable {
    struct Container: Sendable, Equatable {
        /// The process that owns the item, nil for MenuBarAgent's own parts.
        var owner: pid_t?
        var frame: CGRect
        /// False when the item is in the overflow and not visible.
        var isDrawn: Bool
    }

    /// Items on this display, left to right.
    var containers: [Container] = []
    var overflowButtonFrame: CGRect?
    /// True while the user has the overflow spread out (»).
    var overflowIsExpanded = false

    /// False when MenuBarAgent draws no menu bar on this display.
    var hasMenuBar: Bool { !containers.isEmpty }

    /// Items wider than this are NBar's widened item, never an overflowed one.
    static let wideItemWidth: CGFloat = 60

    init(containers: [Container] = [], overflowButtonFrame: CGRect? = nil, overflowIsExpanded: Bool = false) {
        self.containers = containers
        self.overflowButtonFrame = overflowButtonFrame
        self.overflowIsExpanded = overflowIsExpanded
    }

    /// Builds a snapshot from raw frames and works out which items are drawn.
    init(raw: [(owner: pid_t?, frame: CGRect)], overflowFrames: [CGRect], overflowIsExpanded: Bool) {
        let sorted = raw.sorted { $0.frame.minX < $1.frame.minX }
        containers = sorted.enumerated().map { index, item in
            let frame = item.frame
            let overlapsOverflow = overflowFrames.contains { $0.intersection(frame).width > 4 }
            let isDrawn: Bool
            if overlapsOverflow || frame.width <= 1 {
                isDrawn = false
            } else if frame.width > Self.wideItemWidth {
                isDrawn = true
            } else {
                isDrawn = !sorted.enumerated().contains { otherIndex, other in
                    otherIndex != index && other.frame.intersection(frame).width > 6
                }
            }
            return Container(owner: item.owner, frame: frame, isDrawn: isDrawn)
        }
        overflowButtonFrame = overflowFrames.first { $0.width > 1 }
        self.overflowIsExpanded = overflowIsExpanded
    }

    /// Returns whether a frame lies in the menu bar strip of `display`.
    static func isInMenuBarStrip(_ frame: CGRect, of display: CGRect) -> Bool {
        frame.minY >= display.minY - 2
            && frame.minY < display.minY + 40
            && frame.minX >= display.minX - 4
            && frame.maxX <= display.maxX + 4
    }

    /// The drawn frames of `pid`'s items, left to right.
    func drawnFrames(ownedBy pid: pid_t) -> [CGRect] {
        containers.filter { $0.owner == pid && $0.isDrawn }.map(\.frame)
    }

    /// NBar's own drawn item. MenuBarAgent can place the first item a couple
    /// of points left of the notch edge, so `minimumX` has some slack.
    func drawnFrame(ownedBy pid: pid_t, minimumX: CGFloat) -> CGRect? {
        drawnFrames(ownedBy: pid).first { $0.minX >= minimumX - 8 }
    }

    /// Left edge of the nearest drawn item right of `frame`. Unlike NBar's
    /// own frame it does not move when NBar changes width.
    func rightNeighborMinX(of frame: CGRect, excluding pid: pid_t) -> CGFloat? {
        containers
            .filter { $0.owner != pid && $0.isDrawn && $0.frame.minX >= frame.maxX - 6 }
            .map(\.frame.minX)
            .min()
    }

    /// The drawn frame of the `index`-th item of `owner`, counted left to right.
    func drawnFrame(ofItemAt index: Int, ownedBy owner: pid_t) -> CGRect? {
        let frames = drawnFrames(ownedBy: owner)
        return frames.indices.contains(index) ? frames[index] : frames.first
    }

    /// Whether the `index`-th item of `owner` is drawn right of NBar, where it
    /// stays visible in the menu bar.
    func isShownRightOf(_ nbarFrame: CGRect, itemAt index: Int, ownedBy owner: pid_t) -> Bool {
        guard let frame = drawnFrame(ofItemAt: index, ownedBy: owner) else { return false }
        return frame.minX >= nbarFrame.maxX - 2
    }
}
