import AppKit
import SwiftUI

/// NBar's settings window.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(model: model, preferences: model.preferences))
            let window = NSWindow(contentViewController: host)
            window.title = "NBar 设置"
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: 520, height: 420))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        // An accessory app has no Dock icon; make it a regular app while a
        // window is open, so the window can come to the front and appear in ⌘Tab.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var preferences: Preferences
    @StateObject private var tab: ViewState<Int>

    init(model: AppModel, preferences: Preferences, initialTab: Int = 0) {
        self.model = model
        self.preferences = preferences
        _tab = StateObject(wrappedValue: ViewState(initialTab))
    }

    var body: some View {
        TabView(selection: $tab.value) {
            GeneralTab(model: model, preferences: preferences)
                .tabItem { Label("通用", systemImage: "gearshape") }.tag(0)
            MenuBarTab(model: model, preferences: preferences)
                .tabItem { Label("菜单栏", systemImage: "menubar.rectangle") }.tag(1)
            AboutTab(model: model)
                .tabItem { Label("关于", systemImage: "info.circle") }.tag(2)
        }
        .frame(width: 520, height: 420)
    }
}

private struct GeneralTab: View {
    @ObservedObject var model: AppModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        Form {
            Section {
                Toggle("开机自动启动", isOn: Binding(get: { model.launchesAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    .accessibilityIdentifier("launchAtLogin")
            }
            Section {
                LabeledContent("辅助功能权限") {
                    if model.isAuthorized {
                        Label("已授权", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("去授权…") { model.requestPermission() }
                    }
                }
            } footer: {
                Text("NBar 用辅助功能读取、打开和排列菜单栏图标。不联网，不收集任何数据。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct MenuBarTab: View {
    @ObservedObject var model: AppModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        Form {
            if model.hiderState == .unsupported {
                Section {
                    Text("收起原图标需要 macOS 27 或更高版本。在当前系统上，NBar 仍然可以列出并打开所有菜单栏图标。")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Toggle("把第三方图标收进 NBar", isOn: $preferences.hidesOriginalItems)
                        .accessibilityIdentifier("hidesOriginalItems")
                    LabeledContent("状态") { StatusLabel(state: model.hiderState) }
                } footer: {
                    Text("NBar 图标左边的第三方图标会收进 NBar，右边的留在菜单栏上。电池、时钟等系统图标始终留在菜单栏上。")
                        .foregroundStyle(.secondary)
                }

                Section("多块屏幕") {
                    Picker("在哪块屏幕上收起", selection: $preferences.displayMode) {
                        ForEach(CollapseDisplayMode.allCases) { mode in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mode.title)
                                Text(mode.detail)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                            .tag(mode)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                    .accessibilityIdentifier("displayMode")
                }
                .disabled(!preferences.hidesOriginalItems)

                Section {
                    HStack {
                        Text("NBar 图标的位置")
                        Spacer()
                        Button {
                            model.placeNBarIcon()
                        } label: {
                            HStack(spacing: 6) {
                                if model.isPlacingNBar { ProgressView().controlSize(.small) }
                                Text(model.isPlacingNBar ? "正在放置…" : "放到输入法左边")
                            }
                        }
                        .disabled(model.isPlacingNBar || !model.isAuthorized)
                    }
                } footer: {
                    Text("也可以按住 ⌘ 直接拖动菜单栏上的图标来调整顺序。")
                        .foregroundStyle(.secondary)
                }
                .disabled(!preferences.hidesOriginalItems)
            }
        }
        .formStyle(.grouped)
    }
}

private struct StatusLabel: View {
    let state: MenuBarHider.State

    var body: some View {
        switch state {
        case .concealing:
            Label("正在收起", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .needsPlacement:
            Label("NBar 图标在 « 里", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case .nothingToHide:
            Label("NBar 图标太靠左", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case .suspended:
            Label("正在调整", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
        case .disabled, .unsupported:
            Label("未收起", systemImage: "minus.circle").foregroundStyle(.secondary)
        }
    }
}

private struct AboutTab: View {
    @ObservedObject var model: AppModel
    @StateObject private var copiedState = ViewState(false)
    private var copied: Bool { copiedState.value }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            BrandBadge(size: 72)
            Text("NBar")
                .font(.system(size: 22, weight: .bold))
                .padding(.top, 14)
            Text("版本 \(Bundle.main.shortVersion)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            Text("把菜单栏图标收进一个竖向列表，刘海再也挡不住。")
                .foregroundStyle(.secondary)
                .padding(.top, 10)

            HStack(spacing: 10) {
                Button("GitHub 主页") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/jackzhoumg/nbar")!)
                }
                Button("反馈问题") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/jackzhoumg/nbar/issues/new")!)
                }
                Button(copied ? "已复制" : "复制诊断信息") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Diagnostics.report(model: model), forType: .string)
                    copiedState.value = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedState.value = false }
                }
                .help("反馈问题时附上这些信息，方便定位")
                .accessibilityIdentifier("copyDiagnostics")
            }
            .padding(.top, 20)

            Spacer()
            Text("MIT 许可证 · 不联网 · 不收集数据")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
    }
}
