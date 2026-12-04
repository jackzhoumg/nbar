import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panelController: PanelController!
    private var settingsController: SettingsWindowController!
    private var onboardingController: OnboardingWindowController!
    private var hider: MenuBarHider!
    private var arranger: MenuBarArranger!
    private let accessibility = AccessibilityService()
    private let preferences = Preferences.shared
    private lazy var model = AppModel(accessibility: accessibility, preferences: preferences)
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)

        // NBar owns exactly one status item. On macOS 27 an app's items
        // overflow together, so a second item would pull NBar into «.
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "NBar.Main"
        guard let button = statusItem.button else {
            NSApplication.shared.terminate(nil)
            return
        }
        button.toolTip = "NBar"
        button.setAccessibilityLabel("NBar")
        button.target = self
        button.action = #selector(statusItemClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        panelController = PanelController(model: model)
        settingsController = SettingsWindowController(model: model)
        onboardingController = OnboardingWindowController(model: model)
        onboardingController.onFinish = { [weak self] in
            guard let self, self.accessibility.isTrusted else { return }
            self.model.refresh()
        }

        hider = MenuBarHider(statusItem: statusItem, accessibility: accessibility, preferences: preferences)
        hider.onStateChange = { [weak self] state in
            self?.model.hiderState = state
            self?.model.updateKeptVisible()
        }
        hider.onActivate = { [weak self] in self?.panelController.toggle() }
        hider.onContextMenu = { [weak self] in self?.showContextMenu() }
        hider.onPlacementOpportunity = { [weak self] in
            guard let self, !self.model.isPlacingNBar else { return }
            self.model.placeNBarIcon()
        }
        panelController.onVisibilityChange = { [weak self] visible in self?.hider.setPanelOpen(visible) }

        arranger = MenuBarArranger(accessibility: accessibility, hider: hider)
        model.isKeptVisible = { [weak self] item in self?.arranger.isKeptVisible(item) ?? false }
        model.moveItem = { [weak self] item, keep in
            guard let self else { return .failed }
            return await self.arranger.move(item, keepVisible: keep)
        }
        model.placeNBar = { [weak self] in
            guard let self else { return .failed }
            return await self.arranger.placeNBar()
        }
        model.clickDrawnItem = { [weak self] item, secondary in
            guard let self else { return false }
            return await self.arranger.clickDrawnItem(item, secondary: secondary)
        }
        model.showPanel = { [weak self] in self?.panelController.show() }
        model.showSettings = { [weak self] in
            self?.panelController.hide()
            self?.settingsController.show()
        }
        model.showOnboarding = { [weak self] in
            self?.panelController.hide()
            self?.onboardingController.show()
        }

        observeChanges()
        hider.start()

        // First launch, or permission is missing: walk through setup.
        if !preferences.hasCompletedOnboarding || !accessibility.isTrusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.onboardingController.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
    }

    /// Opening NBar again from Finder or Spotlight shows its panel, since it
    /// has no window of its own.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if accessibility.isTrusted {
            panelController.show()
        } else {
            onboardingController.show()
        }
        return false
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            panelController.toggle()
        }
    }

    private func showContextMenu() {
        panelController.hide()
        let menu = NSMenu()
        if hider.isSupported {
            let collapse = ClosureMenuItem(title: "把第三方图标收进 NBar") { [weak self] in
                self?.preferences.hidesOriginalItems.toggle()
            }
            collapse.state = preferences.hidesOriginalItems ? .on : .off
            menu.addItem(collapse)
            menu.addItem(.separator())
        }
        menu.addItem(ClosureMenuItem(title: "设置…", keyEquivalent: ",") { [weak self] in self?.settingsController.show() })
        menu.addItem(ClosureMenuItem(title: "退出 NBar", keyEquivalent: "q") { NSApplication.shared.terminate(nil) })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func observeChanges() {
        let workspace = NSWorkspace.shared.notificationCenter
        // On a display without a notch the status area ends at the app's
        // menus, which change with the frontmost app.
        let activation = workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.hider.update() }
        }
        observers.append((workspace, activation))

        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let observer = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.hider.update()
                    if self.panelController.isVisible { self.model.refresh() }
                }
            }
            observers.append((workspace, observer))
        }

        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.hider.reset() }
        }
        observers.append((NotificationCenter.default, screenObserver))
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.run()
}
