@preconcurrency import AppKit
import Combine
import ServiceManagement

/// The panel's state: the items, how they are grouped, and what the person
/// can do with them.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var items: [StatusBarItem] = []
    @Published private(set) var isAuthorized = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var hasLoadedOnce = false
    @Published var searchText = "" {
        didSet { selectFirstIfNeeded(force: true) }
    }

    /// A short message at the bottom of the panel.
    @Published private(set) var toast: Toast?

    /// The highlighted row, driven by both the pointer and the arrow keys.
    @Published var selectedID: String?

    @Published var hiderState: MenuBarHider.State = .disabled
    @Published private(set) var launchesAtLogin = false

    /// Items that sit right of NBar and stay in the menu bar.
    @Published private(set) var keptVisibleIDs: Set<String> = []
    /// The item being moved, while a move is in progress.
    @Published private(set) var movingID: String?
    @Published private(set) var isPlacingNBar = false

    let preferences: Preferences
    let accessibility: AccessibilityService

    // Supplied by the app delegate.
    var dismissPanel: (() -> Void)?
    var showPanel: (() -> Void)?
    var showSettings: (() -> Void)?
    var showOnboarding: (() -> Void)?
    var isKeptVisible: ((StatusBarItem) -> Bool)?
    var moveItem: ((StatusBarItem, Bool) async -> MenuBarArranger.Outcome)?
    var placeNBar: (() async -> MenuBarArranger.Outcome)?
    /// Clicks an item where it is drawn, when it is in the menu bar.
    var clickDrawnItem: ((StatusBarItem, Bool) async -> Bool)?

    private let scanQueue = DispatchQueue(label: "io.github.jackzhoumg.nbar.accessibility-scan", qos: .userInitiated)
    private var pinnedIDs: Set<String>
    private var permissionTimer: Timer?
    private var toastTask: Task<Void, Never>?

    struct Toast: Equatable {
        enum Style { case success, info, warning }
        let style: Style
        let message: String
    }

    init(accessibility: AccessibilityService, preferences: Preferences) {
        self.accessibility = accessibility
        self.preferences = preferences
        pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: "pinnedStatusItemIDs") ?? [])
        isAuthorized = accessibility.isTrusted
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Fills the model with fixed data, for rendering screenshots.
    func loadPreview(items: [StatusBarItem], keptVisible: Set<String>, state: MenuBarHider.State) {
        self.items = items
        keptVisibleIDs = keptVisible
        hiderState = state
        isAuthorized = true
        hasLoadedOnce = true
        selectedID = collapsedRows.dropFirst().first?.id
    }

    // MARK: Groups

    var isCollapsing: Bool { hiderState == .concealing }

    var filteredItems: [StatusBarItem] {
        items.filter { $0.matches(searchText) }
    }

    /// Items collapsed into NBar, pinned ones first.
    var collapsedRows: [StatusBarItem] {
        let rows = filteredItems.filter { !keptVisibleIDs.contains($0.id) }
        return rows.filter { pinnedIDs.contains($0.id) } + rows.filter { !pinnedIDs.contains($0.id) }
    }

    /// Items that stay in the menu bar.
    var menuBarRows: [StatusBarItem] {
        filteredItems.filter { keptVisibleIDs.contains($0.id) }
    }

    /// Rows in the order they appear on screen.
    var visibleRows: [StatusBarItem] {
        collapsedRows + menuBarRows
    }

    var collapsedCount: Int { items.count - keptVisibleIDs.count }

    func isPinned(_ item: StatusBarItem) -> Bool {
        pinnedIDs.contains(item.id)
    }

    func togglePinned(_ item: StatusBarItem) {
        if pinnedIDs.contains(item.id) {
            pinnedIDs.remove(item.id)
        } else {
            pinnedIDs.insert(item.id)
        }
        UserDefaults.standard.set(Array(pinnedIDs), forKey: "pinnedStatusItemIDs")
        objectWillChange.send()
    }

    func isKeptVisible(_ item: StatusBarItem) -> Bool {
        keptVisibleIDs.contains(item.id)
    }

    func updateKeptVisible() {
        guard let isKeptVisible, isCollapsing else {
            if !keptVisibleIDs.isEmpty, !isCollapsing, movingID == nil {
                // Without collapsing, every icon is in the menu bar anyway.
                keptVisibleIDs = []
            }
            return
        }
        let ids = Set(items.filter(isKeptVisible).map(\.id))
        if ids != keptVisibleIDs { keptVisibleIDs = ids }
    }

    // MARK: Keyboard

    func moveSelection(by offset: Int) {
        let rows = visibleRows
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == selectedID } ?? (offset > 0 ? -1 : rows.count)
        let next = min(max(current + offset, 0), rows.count - 1)
        selectedID = rows[next].id
    }

    func openSelection() {
        guard let item = visibleRows.first(where: { $0.id == selectedID }) ?? visibleRows.first else { return }
        open(item)
    }

    private func selectFirstIfNeeded(force: Bool = false) {
        let rows = visibleRows
        if force || !rows.contains(where: { $0.id == selectedID }) {
            selectedID = rows.first?.id
        }
    }

    // MARK: Permission

    func requestPermission() {
        _ = accessibility.requestTrust()
        openPrivacySettings()
        startPermissionPolling()
    }

    func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: Scanning

    func refresh() {
        let trusted = accessibility.isTrusted
        isAuthorized = trusted
        guard trusted else {
            items = []
            startPermissionPolling()
            return
        }
        guard !isRefreshing else { return }

        isRefreshing = true
        let service = accessibility
        scanQueue.async { [weak self] in
            let result = service.scan()
            DispatchQueue.main.async {
                guard let self else { return }
                self.items = result
                self.updateKeptVisible()
                self.isAuthorized = service.isTrusted
                self.isRefreshing = false
                self.hasLoadedOnce = true
                self.selectFirstIfNeeded()
            }
        }
    }

    // MARK: Actions

    /// Opens the item's menu. `secondary` is a right click, which asks for
    /// the menu the app shows on a right click when it has one.
    func open(_ item: StatusBarItem, secondary: Bool = false) {
        dismissPanel?()
        if isKeptVisible(item), let clickDrawnItem {
            Task {
                // Let the panel close first so the click reaches the icon.
                try? await Task.sleep(for: .milliseconds(80))
                if await clickDrawnItem(item, secondary) { return }
                self.press(item, secondary: secondary)
            }
            return
        }
        press(item, secondary: secondary)
    }

    private func press(_ item: StatusBarItem, secondary: Bool) {
        let service = accessibility
        // Let the panel close first so the item's menu becomes the key menu.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.08) { [weak self] in
            let pressed = service.press(item, preferringShowMenu: secondary)
            guard !pressed else { return }
            let activated = service.activateOwner(of: item)
            DispatchQueue.main.async {
                guard let self else { return }
                if !activated {
                    self.showPanel?()
                    self.showToast(.warning, "暂时无法打开 \(item.ownerName)")
                }
            }
        }
    }

    func activateApplication(for item: StatusBarItem) {
        dismissPanel?()
        if !accessibility.activateOwner(of: item) {
            showPanel?()
            showToast(.warning, "无法打开 \(item.ownerName)")
        }
    }

    /// Moves the item into the menu bar, or back into NBar.
    func setKeptVisible(_ item: StatusBarItem, _ keep: Bool) {
        guard let moveItem, movingID == nil, isKeptVisible(item) != keep else { return }
        movingID = item.id
        Task {
            let outcome = await moveItem(item, keep)
            // The menu bar settles after the move; read it again.
            try? await Task.sleep(for: .seconds(1.5))
            movingID = nil
            updateKeptVisible()
            switch outcome {
            case .moved, .alreadyThere:
                showToast(.success, keep ? "\(item.ownerName) 已放到菜单栏上" : "\(item.ownerName) 已收进 NBar")
            case .notDrawn:
                showToast(.warning, "菜单栏放不下 \(item.ownerName)。接上外接显示器，或退出几个菜单栏应用后再试")
            case .nbarNotDrawn:
                showToast(.warning, "先把 NBar 图标放好，再移动其他图标")
            case .noRoom:
                showToast(.info, "刘海右边放不下更多图标了。先把别的图标收进 NBar，再试一次")
            case .userBusy:
                showToast(.info, "请先松开鼠标和按键")
            case .failed:
                showToast(.warning, "没能移动 \(item.ownerName)，可以按住 ⌘ 手动拖动")
            }
        }
    }

    /// Drags NBar's own icon next to the system icons.
    func placeNBarIcon(onDone: ((MenuBarArranger.Outcome) -> Void)? = nil) {
        guard let placeNBar, !isPlacingNBar else { return }
        isPlacingNBar = true
        Task {
            let outcome = await placeNBar()
            try? await Task.sleep(for: .seconds(1))
            isPlacingNBar = false
            onDone?(outcome)
            switch outcome {
            case .moved, .alreadyThere:
                showToast(.success, "NBar 已放好")
            case .nbarNotDrawn:
                showToast(.info, "NBar 图标在 « 里。点一下菜单栏上的 «，NBar 会自动放好")
            case .userBusy:
                showToast(.info, "请先松开鼠标和按键")
            case .notDrawn, .failed, .noRoom:
                showToast(.warning, "没能放好，可以按住 ⌘ 把 NBar 图标拖到输入法左边")
            }
        }
    }

    func toggleLaunchAtLogin() {
        setLaunchAtLogin(!launchesAtLogin)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            showToast(.warning, "无法更改开机启动：\(error.localizedDescription)")
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func showToast(_ style: Toast.Style, _ message: String) {
        toast = Toast(style: style, message: message)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(style == .warning ? 5 : 3))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    private func startPermissionPolling() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }
                if self.accessibility.isTrusted {
                    timer.invalidate()
                    self.permissionTimer = nil
                    self.isAuthorized = true
                    self.refresh()
                }
            }
        }
    }
}
