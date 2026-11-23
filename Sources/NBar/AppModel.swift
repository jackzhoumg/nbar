@preconcurrency import AppKit
import Combine
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var items: [StatusBarItem] = []
    @Published private(set) var isAuthorized = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var hasLoadedOnce = false
    @Published var searchText = "" {
        didSet { selectFirstIfNeeded(force: true) }
    }
    @Published var notice: String?

    /// The highlighted row, driven by both the pointer and the arrow keys.
    @Published var selectedID: String?

    @Published var hiderState: MenuBarHider.State = .disabled
    @Published var hidesOriginalItems = true
    @Published private(set) var launchesAtLogin = false

    var setHidesOriginalItems: ((Bool) -> Void)?
    var dismissPanel: (() -> Void)?

    let accessibility: AccessibilityService
    private let scanQueue = DispatchQueue(label: "io.github.jackzhoumg.nbar.accessibility-scan", qos: .userInitiated)
    private var pinnedIDs: Set<String>
    private var permissionTimer: Timer?

    init(accessibility: AccessibilityService) {
        self.accessibility = accessibility
        pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: "pinnedStatusItemIDs") ?? [])
        isAuthorized = accessibility.isTrusted
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Lists

    var filteredItems: [StatusBarItem] {
        items.filter { $0.matches(searchText) }
    }

    var filteredPinnedItems: [StatusBarItem] {
        filteredItems.filter { pinnedIDs.contains($0.id) }
    }

    var filteredOtherItems: [StatusBarItem] {
        filteredItems.filter { !pinnedIDs.contains($0.id) }
    }

    /// Rows in the order they appear on screen.
    var visibleRows: [StatusBarItem] {
        filteredPinnedItems + filteredOtherItems
    }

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
                self.isAuthorized = service.isTrusted
                self.isRefreshing = false
                self.hasLoadedOnce = true
                self.selectFirstIfNeeded()
            }
        }
    }

    // MARK: Actions

    func open(_ item: StatusBarItem) {
        dismissPanel?()
        let service = accessibility
        // Let the panel close first so the item's menu becomes the key menu.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.08) { [weak self] in
            let pressed = service.press(item)
            guard !pressed else { return }
            let activated = service.activateOwner(of: item)
            DispatchQueue.main.async {
                self?.showNotice(activated ? "\(item.ownerName) 不支持直接展开，已为你打开应用" : "暂时无法打开 \(item.title)")
            }
        }
    }

    func activateApplication(for item: StatusBarItem) {
        dismissPanel?()
        if !accessibility.activateOwner(of: item) {
            showNotice("无法打开 \(item.ownerName)")
        }
    }

    func toggleHidesOriginalItems() {
        hidesOriginalItems.toggle()
        setHidesOriginalItems?(hidesOriginalItems)
    }

    func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showNotice("无法更改开机启动：\(error.localizedDescription)")
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func showAbout() {
        dismissPanel?()
        NSApplication.shared.activate()
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "NBar",
            .credits: NSAttributedString(
                string: "把菜单栏图标收进一个竖向列表。\n数据只在本机处理。",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: NSColor.secondaryLabelColor
                ]
            )
        ])
    }

    func showNotice(_ message: String) {
        notice = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.notice == message { self?.notice = nil }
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
