import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum PanelMetrics {
    static let width: CGFloat = 340
    static let headerHeight: CGFloat = 98
    static let bannerHeight: CGFloat = 92
    static let rowHeight: CGFloat = 40
    static let sectionHeaderHeight: CGFloat = 30
    static let footerHeight: CGFloat = 32
    static let minimumListHeight: CGFloat = 140
    static let maximumHeight: CGFloat = 600
    static let permissionHeight: CGFloat = 300
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    let closePanel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if model.isAuthorized {
                header
                if let banner = placementBanner {
                    banner
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Divider().opacity(0.5)
                content
                    .frame(maxHeight: .infinity)
                Divider().opacity(0.5)
                footer
            } else {
                PermissionNeededView(model: model)
            }
        }
        .frame(width: PanelMetrics.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(toast: toast)
                    .padding(.bottom, PanelMetrics.footerHeight + 10)
                    .padding(.horizontal, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.28), value: model.toast)
        .animation(.easeOut(duration: 0.2), value: model.hiderState)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 9) {
                BrandBadge(size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("NBar")
                        .font(.system(size: 13, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Spacer()
                HeaderButton(symbol: "gearshape", help: "设置") { model.showSettings?() }
                    .accessibilityIdentifier("settings")
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("搜索", text: $model.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !model.searchText.isEmpty {
                    Button {
                        model.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("清除")
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        if model.isRefreshing && !model.hasLoadedOnce { return "正在读取菜单栏…" }
        switch model.hiderState {
        case .concealing:
            return "\(model.collapsedCount) 个图标收在这里"
        case .unsupported:
            return "\(model.items.count) 个图标"
        case .disabled where !model.preferences.hidesOriginalItems:
            return "\(model.items.count) 个图标 · 收起已关闭"
        default:
            return "\(model.items.count) 个图标"
        }
    }

    // MARK: Placement

    private var placementBanner: PlacementBanner? {
        guard model.preferences.hidesOriginalItems else { return nil }
        switch model.hiderState {
        case .needsPlacement:
            return PlacementBanner(
                title: "NBar 图标在系统的 « 里",
                message: "点一下菜单栏上的 «，NBar 会自动把自己放到输入法左边。接了外接屏时也可以直接点下面的按钮。",
                actionTitle: "帮我放好",
                model: model
            )
        case .nothingToHide:
            return PlacementBanner(
                title: "NBar 图标的位置太靠左",
                message: "它左边没有图标可收。放到输入法左边后，第三方图标都会收进来。",
                actionTitle: "帮我放好",
                model: model
            )
        default:
            return nil
        }
    }

    // MARK: List

    @ViewBuilder
    private var content: some View {
        if model.isRefreshing && !model.hasLoadedOnce {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.items.isEmpty {
            EmptyState(
                symbol: "menubar.rectangle",
                title: "没有可收纳的图标",
                message: "第三方应用的菜单栏图标会显示在这里。系统图标，比如电池和时钟，留在菜单栏上。"
            )
        } else if model.visibleRows.isEmpty {
            EmptyState(symbol: "magnifyingglass", title: "没有找到“\(model.searchText)”", message: nil)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if model.isCollapsing {
                            ItemSection(
                                title: "收在 NBar 里",
                                items: model.collapsedRows,
                                keepVisible: false,
                                emptyHint: "拖到这里，收进 NBar",
                                model: model
                            )
                            ItemSection(
                                title: "菜单栏上",
                                items: model.menuBarRows,
                                keepVisible: true,
                                emptyHint: "把图标拖到这里，让它一直显示在菜单栏上",
                                model: model
                            )
                        } else {
                            ItemSection(title: nil, items: model.visibleRows, keepVisible: nil, emptyHint: nil, model: model)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
                .onChange(of: model.selectedID) { _, id in
                    guard let id else { return }
                    proxy.scrollTo(id)
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            KeyHint(keys: "↩", label: "打开")
            KeyHint(keys: "右键", label: "应用菜单")
            if model.isCollapsing {
                KeyHint(keys: "拖动", label: "换分组")
            }
            Spacer()
        }
        .font(.system(size: 11))
        .padding(.horizontal, 12)
        .frame(height: PanelMetrics.footerHeight)
    }
}

// MARK: - Sections

private struct ItemSection: View {
    let title: String?
    let items: [StatusBarItem]
    /// The group this section stands for, nil when the list is not grouped.
    let keepVisible: Bool?
    let emptyHint: String?
    @ObservedObject var model: AppModel
    @StateObject private var targeted = ViewState(false)

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                HStack {
                    Text(title)
                    Spacer()
                    if !items.isEmpty {
                        Text("\(items.count)")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .frame(height: PanelMetrics.sectionHeaderHeight, alignment: .bottom)
                .padding(.bottom, 3)
            }

            if items.isEmpty, let emptyHint, model.searchText.isEmpty {
                Text(emptyHint)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: PanelMetrics.rowHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(targeted.value ? 0.6 : 0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                    .padding(.horizontal, 2)
            }

            ForEach(items) { item in
                StatusItemRow(item: item, model: model)
                    .id(item.id)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.accentColor.opacity(targeted.value ? 0.12 : 0))
        )
        .onDrop(of: [UTType.text], isTargeted: keepVisible == nil ? nil : $targeted.value) { providers in
            guard let keepVisible, let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let id = object as? String else { return }
                DispatchQueue.main.async {
                    guard let item = model.items.first(where: { $0.id == id }) else { return }
                    model.setKeptVisible(item, keepVisible)
                }
            }
            return true
        }
    }
}

// MARK: - Rows

private struct StatusItemRow: View {
    let item: StatusBarItem
    @ObservedObject var model: AppModel

    private var isSelected: Bool { model.selectedID == item.id }
    private var isMoving: Bool { model.movingID == item.id }
    private var isPinned: Bool { model.isPinned(item) }
    private var isKeptVisible: Bool { model.isKeptVisible(item) }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22)
                .opacity(isMoving ? 0.4 : 1)

            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                if isMoving {
                    Text(isKeptVisible ? "正在收进 NBar…" : "正在放到菜单栏上…")
                        .font(.system(size: 11))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                } else if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            if isMoving {
                ProgressView()
                    .controlSize(.small)
            } else {
                if isPinned, !isKeptVisible {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                        .help("已置顶")
                }
                if isSelected {
                    ItemActionsButton(item: item, model: model)
                        .frame(width: 22, height: 22)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PanelMetrics.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { model.selectedID = item.id }
        }
        .onTapGesture { model.open(item) }
        // A right click does what it would do on the icon itself.
        .overlay(RightClickCatcher { model.open(item, secondary: true) })
        .onDrag {
            NSItemProvider(object: item.id as NSString)
        }
        .disabled(model.movingID != nil && !isMoving)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("row.\(item.id)")
        .accessibilityHint("打开 \(item.ownerName) 的菜单")
        .accessibilityAction(named: "打开右键菜单") { model.open(item, secondary: true) }
        .accessibilityAction(named: "打开应用") { model.activateApplication(for: item) }
        .accessibilityAction(named: isPinned ? "取消置顶" : "置顶") { model.togglePinned(item) }
        .modifier(MoveActions(item: item, model: model))
    }
}

/// VoiceOver actions for moving an item, only while NBar is collapsing.
private struct MoveActions: ViewModifier {
    let item: StatusBarItem
    @ObservedObject var model: AppModel

    func body(content: Content) -> some View {
        if model.isCollapsing {
            content.accessibilityAction(named: model.isKeptVisible(item) ? "收进 NBar" : "放到菜单栏上") {
                model.setKeptVisible(item, !model.isKeptVisible(item))
            }
        } else {
            content
        }
    }
}

/// NBar's own actions for an item, in a native menu behind the ⋯ button.
private struct ItemActionsButton: NSViewRepresentable {
    let item: StatusBarItem
    @ObservedObject var model: AppModel

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.showMenu(_:)))
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "更多操作")
        button.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        button.contentTintColor = .white
        button.toolTip = "更多操作"
        button.setAccessibilityIdentifier("actions")
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.item = item
        context.coordinator.model = model
    }

    func makeCoordinator() -> Coordinator { Coordinator(item: item, model: model) }

    @MainActor
    final class Coordinator: NSObject {
        var item: StatusBarItem
        var model: AppModel

        init(item: StatusBarItem, model: AppModel) {
            self.item = item
            self.model = model
        }

        @objc func showMenu(_ sender: NSButton) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            add(menu, "打开菜单", symbol: "filemenu.and.selection") { $0.model.open($0.item) }
            add(menu, "打开右键菜单", symbol: "contextualmenu.and.cursorarrow") { $0.model.open($0.item, secondary: true) }
            add(menu, "打开 \(item.ownerName)", symbol: "macwindow") { $0.model.activateApplication(for: $0.item) }
            menu.addItem(.separator())
            if model.isCollapsing {
                let kept = model.isKeptVisible(item)
                add(menu, kept ? "收进 NBar" : "放到菜单栏上", symbol: kept ? "tray.and.arrow.down" : "menubar.arrow.up.rectangle") {
                    $0.model.setKeptVisible($0.item, !kept)
                }
            }
            if !model.isKeptVisible(item) {
                let pinned = model.isPinned(item)
                add(menu, pinned ? "取消置顶" : "在 NBar 中置顶", symbol: pinned ? "pin.slash" : "pin") { $0.model.togglePinned($0.item) }
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
        }

        private func add(_ menu: NSMenu, _ title: String, symbol: String, action: @escaping (Coordinator) -> Void) {
            let entry = ClosureMenuItem(title: title) { [weak self] in
                guard let self else { return }
                action(self)
            }
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(entry)
        }
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func run() { handler() }
}

/// Catches right clicks on a SwiftUI view without blocking left clicks,
/// hovering, scrolling or dragging.
private struct RightClickCatcher: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.action = action
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.action = action
    }

    final class CatcherView: NSView {
        var action: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            // Claim the click only while a right mouse button is going down.
            guard let type = NSApp.currentEvent?.type, type == .rightMouseDown else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) {
            action?()
        }
    }
}

// MARK: - Supporting views

private struct PlacementBanner: View {
    let title: String
    let message: String
    let actionTitle: String?
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.left.and.right.square")
                .font(.system(size: 16))
                .foregroundStyle(Color.accentColor)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle {
                    Button {
                        model.placeNBarIcon()
                    } label: {
                        HStack(spacing: 6) {
                            if model.isPlacingNBar { ProgressView().controlSize(.mini) }
                            Text(model.isPlacingNBar ? "正在放置…" : actionTitle)
                        }
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isPlacingNBar)
                    .padding(.top, 4)
                    .accessibilityIdentifier("placeNBar")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct ToastView: View {
    let toast: AppModel.Toast

    private var symbol: String {
        switch toast.style {
        case .success: "checkmark.circle.fill"
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch toast.style {
        case .success: .green
        case .info: .accentColor
        case .warning: .orange
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
            Text(toast.message)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("toast")
    }
}

private struct HeaderButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @StateObject private var hovering = ViewState(false)

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(Color.primary.opacity(hovering.value ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering.value = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            if let message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct KeyHint: View {
    let keys: String
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 15)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(label)
        }
        .foregroundStyle(.tertiary)
    }
}

struct BrandBadge: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: BrandMark.badgeImage(size: size))
            .resizable()
            .frame(width: size, height: size)
            .shadow(color: Color(nsColor: Palette.gradientBottom).opacity(0.35), radius: size * 0.12, y: size * 0.05)
    }
}

/// Shown in the panel until Accessibility is granted. The steps live in the
/// onboarding window.
private struct PermissionNeededView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            BrandBadge(size: 52)
            Text("NBar 需要辅助功能权限")
                .font(.system(size: 15, weight: .semibold))
                .padding(.top, 14)
            Text("用来读取和打开菜单栏图标。数据只在这台 Mac 上处理。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
                .padding(.top, 5)
            Button("开始设置") { model.showOnboarding?() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 16)
                .accessibilityIdentifier("startSetup")
            Spacer(minLength: 20)
        }
        .frame(maxWidth: .infinity)
    }
}

extension Bundle {
    var shortVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
