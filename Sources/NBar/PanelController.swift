import AppKit
import Combine
import SwiftUI

@MainActor
final class PanelController: NSObject {
    var onVisibilityChange: ((Bool) -> Void)?

    private let panel: StatusPanel
    private let model: AppModel
    private let hostingView: NSHostingView<ContentView>
    private var cancellables: Set<AnyCancellable> = []
    private var outsideClickMonitor: Any?
    private var anchorPoint: NSPoint?
    private var shownAt: Date?

    init(model: AppModel) {
        self.model = model

        panel = StatusPanel(
            contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 400),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )

        hostingView = NSHostingView(rootView: ContentView(model: model, closePanel: {}))

        super.init()

        hostingView.rootView = ContentView(model: model) { [weak self] in self?.hide() }
        panel.contentView = makeBackground(containing: hostingView)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.onKey = { [weak self] key in self?.handle(key) ?? false }

        // The panel is not closed when it loses key status: on macOS 27 an
        // accessory app can lose key focus right after opening. It closes on
        // a click elsewhere, Esc, opening an item, or switching apps.
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                guard
                    let self,
                    let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                    app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                    let shownAt = self.shownAt,
                    Date().timeIntervalSince(shownAt) > 0.5
                else { return }
                self.hide()
            }
            .store(in: &cancellables)

        model.dismissPanel = { [weak self] in self?.hide() }

        // Resize the panel when its content changes, keeping the top edge.
        Publishers.CombineLatest4(model.$items, model.$searchText, model.$isAuthorized, model.$hiderState)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateSize(animated: true) }
            .store(in: &cancellables)
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        panel.isVisible ? hide() : show()
    }

    func show() {
        anchorPoint = NSEvent.mouseLocation
        shownAt = Date()
        model.searchText = ""
        model.selectedID = model.visibleRows.first?.id
        model.refresh()
        updateSize(animated: false)

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
        focusSearchField()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.hide() }
        }
        onVisibilityChange?(true)
    }

    func hide() {
        guard panel.isVisible else { return }
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        shownAt = nil
        panel.orderOut(nil)
        onVisibilityChange?(false)
    }

    // MARK: Layout

    private func preferredHeight() -> CGFloat {
        guard model.isAuthorized else { return PanelMetrics.permissionHeight }

        let pinned = model.filteredPinnedItems.count
        let others = model.filteredOtherItems.count
        var list = CGFloat(pinned + others) * PanelMetrics.rowHeight + 12
        if pinned > 0 { list += PanelMetrics.sectionHeaderHeight * 2 + 4 }
        list = max(list, PanelMetrics.minimumListHeight)

        let hasHint = model.hidesOriginalItems
            && (model.hiderState == .needsPlacement || model.hiderState == .nothingToHide)
        let chrome = PanelMetrics.headerHeight + PanelMetrics.footerHeight + (hasHint ? PanelMetrics.hintHeight : 0)
        return min(chrome + list, PanelMetrics.maximumHeight)
    }

    private func updateSize(animated: Bool) {
        let height = preferredHeight().rounded()
        let frame = targetFrame(height: height)
        guard panel.frame != frame else { return }
        panel.setFrame(frame, display: true, animate: animated && panel.isVisible)
    }

    /// Places the panel below the menu bar, under the point that was clicked.
    private func targetFrame(height: CGFloat) -> NSRect {
        let anchor = anchorPoint ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            return NSRect(x: 0, y: 0, width: PanelMetrics.width, height: height)
        }
        let width = PanelMetrics.width
        let x = min(max(anchor.x - width / 2, visible.minX + 8), visible.maxX - width - 8)
        let y = visible.maxY - height - 6
        return NSRect(x: x.rounded(), y: y, width: width, height: height)
    }

    private func makeBackground(containing content: NSView) -> NSView {
        let container: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 16
            glass.contentView = content
            container = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 14
            effect.layer?.cornerCurve = .continuous
            effect.layer?.masksToBounds = true
            content.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                content.topAnchor.constraint(equalTo: effect.topAnchor),
                content.bottomAnchor.constraint(equalTo: effect.bottomAnchor)
            ])
            container = effect
        }
        return container
    }

    // MARK: Keyboard

    private func handle(_ key: StatusPanel.Key) -> Bool {
        switch key {
        case .up:
            model.moveSelection(by: -1)
        case .down:
            model.moveSelection(by: 1)
        case .enter:
            model.openSelection()
        case .escape:
            if model.searchText.isEmpty {
                hide()
            } else {
                model.searchText = ""
            }
        }
        return true
    }

    private func focusSearchField() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let field = Self.firstTextField(in: self.hostingView) else { return }
            self.panel.makeFirstResponder(field)
        }
    }

    private static func firstTextField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for subview in view.subviews {
            if let field = firstTextField(in: subview) { return field }
        }
        return nil
    }
}

final class StatusPanel: NSPanel {
    enum Key { case up, down, enter, escape }

    var onKey: ((Key) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Arrow keys, Return and Escape drive the list even while the search
    /// field is being edited.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let key = Self.key(for: event), onKey?(key) == true {
            return
        }
        super.sendEvent(event)
    }

    private static func key(for event: NSEvent) -> Key? {
        switch event.keyCode {
        case 126: return .up
        case 125: return .down
        case 36, 76: return .enter
        case 53: return .escape
        default: return nil
        }
    }
}
