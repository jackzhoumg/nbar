import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panelController: PanelController!
    private var hider: MenuBarHider!
    private let accessibility = AccessibilityService()
    private lazy var model = AppModel(accessibility: accessibility)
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

        hider = MenuBarHider(statusItem: statusItem, accessibility: accessibility)
        hider.onStateChange = { [weak self] state in self?.model.hiderState = state }
        hider.onActivate = { [weak self] in self?.panelController.toggle() }
        hider.onContextMenu = { [weak self] in self?.showContextMenu() }
        panelController.onVisibilityChange = { [weak self] visible in self?.hider.setPanelOpen(visible) }

        model.hidesOriginalItems = hider.isEnabled
        model.setHidesOriginalItems = { [weak self] enabled in self?.hider.isEnabled = enabled }

        observeChanges()
        hider.start()

        // First launch: guide the user through granting permission.
        if !accessibility.isTrusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.panelController.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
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
            let hideItem = NSMenuItem(title: "收起原状态栏图标", action: #selector(toggleHiding), keyEquivalent: "")
            hideItem.state = hider.isEnabled ? .on : .off
            menu.addItem(hideItem)
        }

        let loginItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.state = model.launchesAtLogin ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "关于 NBar", action: #selector(showAbout), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "退出 NBar", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }

        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func toggleHiding() { model.toggleHidesOriginalItems() }
    @objc private func toggleLaunchAtLogin() { model.toggleLaunchAtLogin() }
    @objc private func showAbout() { model.showAbout() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private func observeChanges() {
        let workspace = NSWorkspace.shared.notificationCenter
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
