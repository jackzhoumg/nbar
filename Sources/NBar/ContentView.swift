import AppKit
import SwiftUI

enum PanelMetrics {
    static let width: CGFloat = 340
    static let headerHeight: CGFloat = 104
    static let hintHeight: CGFloat = 70
    static let rowHeight: CGFloat = 44
    static let sectionHeaderHeight: CGFloat = 26
    static let footerHeight: CGFloat = 34
    static let minimumListHeight: CGFloat = 150
    static let maximumHeight: CGFloat = 560
    static let permissionHeight: CGFloat = 430
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    let closePanel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if model.isAuthorized {
                header
                if let hint = placementHint {
                    HintCard(text: hint)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
                Divider().opacity(0.6)
                content
                    .frame(maxHeight: .infinity)
                Divider().opacity(0.6)
                footer
            } else {
                PermissionView(model: model)
            }
        }
        .frame(width: PanelMetrics.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 12, weight: .medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.08)))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    .padding(.bottom, 44)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.notice)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                BrandBadge(size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("NBar")
                        .font(.system(size: 14, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                SettingsMenu(model: model)
            }

            HStack(spacing: 7) {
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
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        if model.isRefreshing && !model.hasLoadedOnce { return "正在读取…" }
        let count = model.items.count
        return model.hiderState == .concealing ? "\(count) 个图标已收起" : "\(count) 个图标"
    }

    private var placementHint: String? {
        guard model.hidesOriginalItems else { return nil }
        switch model.hiderState {
        case .needsPlacement:
            return "NBar 现在在系统的 « 里。点开 «，按住 ⌘ 把 NBar 图标拖到右侧，比如输入法左边。"
        case .nothingToHide:
            return "NBar 左边没有可收起的图标。按住 ⌘ 把 NBar 图标往右拖，它左边的图标会自动收起。"
        case .disabled, .concealing, .unsupported:
            return nil
        }
    }

    // MARK: Content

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
                message: "第三方应用的状态栏图标会显示在这里。"
            )
        } else if model.visibleRows.isEmpty {
            EmptyState(symbol: "magnifyingglass", title: "没有找到“\(model.searchText)”", message: nil)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        section("置顶", items: model.filteredPinnedItems)
                        section(model.filteredPinnedItems.isEmpty ? nil : "全部", items: model.filteredOtherItems)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
                .onChange(of: model.selectedID) { _, id in
                    guard let id else { return }
                    proxy.scrollTo(id)
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String?, items: [StatusBarItem]) -> some View {
        if !items.isEmpty {
            if let title {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .frame(height: PanelMetrics.sectionHeaderHeight, alignment: .bottom)
                    .padding(.bottom, 2)
            }
            ForEach(items) { item in
                StatusItemRow(
                    item: item,
                    isPinned: model.isPinned(item),
                    isSelected: model.selectedID == item.id,
                    model: model
                )
                .id(item.id)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if model.hiderState == .concealing {
                Label("原图标已收起", systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
            } else {
                Text("NBar \(Bundle.main.shortVersion)")
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            KeyHint(keys: "↑↓", label: "选择")
            KeyHint(keys: "↩", label: "打开")
        }
        .font(.system(size: 11))
        .padding(.horizontal, 12)
        .frame(height: PanelMetrics.footerHeight)
    }
}

// MARK: - Rows

private struct StatusItemRow: View {
    let item: StatusBarItem
    let isPinned: Bool
    let isSelected: Bool
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            if isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
            }
            if isSelected {
                Text("↩")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PanelMetrics.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { model.selectedID = item.id }
        }
        .onTapGesture { model.open(item) }
        .contextMenu {
            Button("打开菜单") { model.open(item) }
            Button("打开 \(item.ownerName)") { model.activateApplication(for: item) }
            Divider()
            Button(isPinned ? "取消置顶" : "置顶") { model.togglePinned(item) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("打开 \(item.title) 的菜单")
    }
}

// MARK: - Settings

struct SettingsMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            if model.hiderState != .unsupported {
                Toggle("收起原状态栏图标", isOn: Binding(
                    get: { model.hidesOriginalItems },
                    set: { _ in model.toggleHidesOriginalItems() }
                ))
            }
            Toggle("开机自动启动", isOn: Binding(
                get: { model.launchesAtLogin },
                set: { _ in model.toggleLaunchAtLogin() }
            ))
            Divider()
            Button("刷新列表") { model.refresh() }
            Button("辅助功能设置…") { model.openPrivacySettings() }
            Divider()
            Button("关于 NBar") { model.showAbout() }
            Button("退出 NBar") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("设置")
    }
}

// MARK: - Supporting views

private struct HintCard: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "hand.point.up.left.fill")
                .font(.system(size: 12))
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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

// MARK: - Permission onboarding

private struct PermissionView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                SettingsMenu(model: model)
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)

            BrandBadge(size: 64)
                .padding(.top, 6)

            Text("欢迎使用 NBar")
                .font(.system(size: 17, weight: .semibold))
                .padding(.top, 16)
            Text("把菜单栏图标收进一个竖向列表，\n刘海再也挡不住。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 10) {
                StepRow(number: 1, text: "点击下方按钮，打开“辅助功能”设置")
                StepRow(number: 2, text: "打开 NBar 的开关")
                StepRow(number: 3, text: "回到这里，NBar 会自动继续")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.top, 18)

            Button {
                model.requestPermission()
            } label: {
                Text("打开辅助功能设置")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Text("NBar 只用辅助功能读取和点击菜单栏图标，数据不会离开这台 Mac。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .padding(.top, 12)

            Spacer(minLength: 12)
        }
    }
}

private struct StepRow: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Color.accentColor, in: Circle())
            Text(text)
                .font(.system(size: 12))
        }
    }
}

extension Bundle {
    var shortVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
