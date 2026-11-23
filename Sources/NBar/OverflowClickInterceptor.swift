import AppKit

/// Catches clicks on MenuBarAgent's « button before macOS handles them.
///
/// The shield window over « is only a picture: MenuBarAgent moves « whenever
/// it reflows the bar, so a window can lag behind it for a moment and a click
/// would reach « and spread every collapsed item. An event tap sees the click
/// first, wherever « is, and routes it to NBar instead.
///
/// The tap needs the Accessibility permission NBar already has. It only does
/// work for clicks inside the menu bar strip and passes everything else on
/// untouched.
@MainActor
final class OverflowClickInterceptor {
    /// Decides, for a mouse-down at a point in global display coordinates
    /// (origin top left), whether the click belongs to NBar.
    var shouldIntercept: (CGPoint) -> Bool = { _ in false }
    /// Called on the main thread with `true` for a right click.
    var onClick: ((Bool) -> Void)?

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// Buttons whose mouse-down was swallowed; their mouse-up is swallowed too.
    private var swallowedButtons: Set<CGMouseButton> = []

    var isRunning: Bool { tap != nil }

    /// Starts the tap. Returns false when macOS refuses it, which happens
    /// until Accessibility is granted.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: interceptorCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        runLoopSource = source
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        swallowedButtons.removeAll()
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS disables a tap that answers too slowly. Turn it back on.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .leftMouseDown, .rightMouseDown:
            let isRight = type == .rightMouseDown
            if shouldIntercept(event.location) {
                swallowedButtons.insert(isRight ? .right : .left)
                DispatchQueue.main.async { [weak self] in self?.onClick?(isRight) }
                return nil
            }
        case .leftMouseUp:
            if swallowedButtons.remove(.left) != nil { return nil }
        case .rightMouseUp:
            if swallowedButtons.remove(.right) != nil { return nil }
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}

/// The tap's run loop source is on the main run loop, so the callback runs on
/// the main thread.
private let interceptorCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let interceptor = Unmanaged<OverflowClickInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
    return MainActor.assumeIsolated {
        interceptor.handle(type: type, event: event)
    }
}
