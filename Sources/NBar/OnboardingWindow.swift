import AppKit
import SwiftUI

/// The first-run guide: permission, placing NBar's icon, and how to use it.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: AppModel
    var onFinish: (() -> Void)?

    init(model: AppModel) {
        self.model = model
    }

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        if window == nil {
            let view = OnboardingView(model: model) { [weak self] in self?.finish() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "欢迎使用 NBar"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.setContentSize(NSSize(width: 560, height: 460))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func finish() {
        model.preferences.hasCompletedOnboarding = true
        window?.close()
        onFinish?()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

enum OnboardingStep: Int, CaseIterable {
    case welcome, permission, placement, done
}

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    let finish: () -> Void
    @StateObject private var current: ViewState<OnboardingStep>

    init(model: AppModel, initialStep: OnboardingStep = .welcome, finish: @escaping () -> Void) {
        self.model = model
        self.finish = finish
        _current = StateObject(wrappedValue: ViewState(initialStep))
    }

    private var step: OnboardingStep {
        get { current.value }
        nonmutating set { current.value = newValue }
    }

    private var steps: [OnboardingStep] {
        model.hiderState == .unsupported ? [.welcome, .permission, .done] : OnboardingStep.allCases
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case .welcome: WelcomeStep()
                case .permission: PermissionStep(model: model)
                case .placement: PlacementStep(model: model)
                case .done: DoneStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .id(step)

            HStack {
                HStack(spacing: 6) {
                    ForEach(steps, id: \.self) { item in
                        Capsule()
                            .fill(item == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: item == step ? 18 : 6, height: 6)
                    }
                }
                Spacer()
                if step == .placement {
                    Button("跳过") { advance() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
                Button(primaryTitle) { primaryAction() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(step == .permission && !model.isAuthorized)
                    .accessibilityIdentifier("onboardingPrimary")
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 22)
        }
        .frame(width: 560, height: 460)
        .animation(.spring(duration: 0.35), value: step)
        .onChange(of: model.isAuthorized) { _, granted in
            // Move on by itself once the switch is turned on.
            if granted, step == .permission {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { advance() }
            }
        }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "开始设置"
        case .permission: model.isAuthorized ? "继续" : "等待授权…"
        case .placement: model.hiderState == .concealing ? "继续" : "稍后再说"
        case .done: "开始使用"
        }
    }

    private func primaryAction() {
        if step == .done {
            finish()
        } else {
            advance()
        }
    }

    private func advance() {
        guard let index = steps.firstIndex(of: step), index + 1 < steps.count else {
            finish()
            return
        }
        var next = steps[index + 1]
        // Skip permission when it is already granted.
        if next == .permission, model.isAuthorized, index + 2 < steps.count {
            next = steps[index + 2]
        }
        step = next
    }
}

// MARK: - Steps

private struct StepLayout<Illustration: View, Content: View>: View {
    let title: String
    let message: String
    @ViewBuilder let illustration: Illustration
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            illustration
                .frame(height: 150)
                .padding(.top, 44)
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .padding(.top, 22)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 420)
                .padding(.top, 8)
            content
                .padding(.top, 18)
            Spacer(minLength: 0)
        }
    }
}

private struct WelcomeStep: View {
    var body: some View {
        StepLayout(
            title: "欢迎使用 NBar",
            message: "菜单栏图标一多，就会被刘海挡住。NBar 把它们收进一个竖向列表，想用哪个点哪个，用完自动收回。"
        ) {
            MenuBarIllustration()
        } content: {
            EmptyView()
        }
    }
}

private struct PermissionStep: View {
    @ObservedObject var model: AppModel

    var body: some View {
        StepLayout(
            title: "允许 NBar 使用辅助功能",
            message: "NBar 靠辅助功能读取菜单栏图标、打开它们的菜单，并调整它们的位置。数据只在这台 Mac 上处理，不联网。"
        ) {
            Image(systemName: model.isAuthorized ? "checkmark.shield.fill" : "lock.shield")
                .font(.system(size: 76, weight: .light))
                .foregroundStyle(model.isAuthorized ? Color.green : Color.accentColor)
                .symbolRenderingMode(.hierarchical)
                .contentTransition(.symbolEffect(.replace))
        } content: {
            if model.isAuthorized {
                Label("已授权", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 13, weight: .medium))
            } else {
                VStack(spacing: 10) {
                    Button("打开辅助功能设置") { model.requestPermission() }
                        .controlSize(.large)
                        .accessibilityIdentifier("openAccessibilitySettings")
                    Text("在列表中打开 NBar 的开关，NBar 会自动继续。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

private struct PlacementStep: View {
    @ObservedObject var model: AppModel

    var body: some View {
        StepLayout(title: "放好 NBar 图标", message: message) {
            PlacementIllustration()
        } content: {
            switch model.hiderState {
            case .concealing:
                Label("已就绪，第三方图标已经收进 NBar", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 13, weight: .medium))
            case .needsPlacement:
                Label("点一下菜单栏上的 «", systemImage: "cursorarrow.click")
                    .font(.system(size: 13, weight: .medium))
            default:
                Button {
                    model.placeNBarIcon()
                } label: {
                    HStack(spacing: 6) {
                        if model.isPlacingNBar { ProgressView().controlSize(.small) }
                        Text(model.isPlacingNBar ? "正在放置…" : "帮我放好")
                    }
                }
                .controlSize(.large)
                .disabled(model.isPlacingNBar)
            }
        }
    }

    private var message: String {
        switch model.hiderState {
        case .needsPlacement:
            "NBar 的图标刚被系统收进了 «。点一下菜单栏上的 «，NBar 会自动把自己放到输入法左边。"
        case .concealing:
            "NBar 图标左边的图标会收进 NBar，右边的留在菜单栏上。以后想调整，按住 ⌘ 拖动图标即可。"
        default:
            "NBar 图标要放在输入法左边，它左边的第三方图标才会收进来。点下面的按钮，NBar 会自己挪过去。"
        }
    }
}

private struct DoneStep: View {
    var body: some View {
        StepLayout(title: "准备好了", message: "几个小技巧：") {
            BrandBadge(size: 96)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                Tip(symbol: "cursorarrow.click", text: "点菜单栏上的 NBar 标志，打开图标列表")
                Tip(symbol: "contextualmenu.and.cursorarrow", text: "在列表里右键一个图标，打开它的右键菜单")
                Tip(symbol: "hand.draw", text: "把图标拖到“菜单栏上”，让它一直显示")
                Tip(symbol: "keyboard", text: "打开列表后直接打字搜索，↩ 打开")
            }
        }
    }
}

private struct Tip: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 20)
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.system(size: 13))
        }
    }
}

// MARK: - Illustrations

/// A menu bar whose icons slide under the notch, and the column they move to.
private struct MenuBarIllustration: View {
    @StateObject private var animated = ViewState(false)
    private var collapsed: Bool { animated.value }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 360, height: 30)
                HStack(spacing: 8) {
                    Capsule().fill(.black).frame(width: 90, height: 30)
                    ForEach(0..<6, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.primary.opacity(0.55))
                            .frame(width: 14, height: 14)
                            .opacity(collapsed ? 0 : 1)
                            .offset(x: collapsed ? -CGFloat(index) * 22 : 0)
                    }
                    Image(nsImage: BrandMark.templateImage(pointSize: 15))
                        .renderingMode(.template)
                        .foregroundStyle(Color.primary)
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.primary.opacity(0.3))
                            .frame(width: 14, height: 14)
                    }
                }
            }
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.8)).frame(width: 16, height: 16)
                        RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.25)).frame(width: CGFloat(90 - index * 14), height: 8)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(width: 170, height: 26)
                }
            }
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .opacity(collapsed ? 1 : 0)
            .offset(y: collapsed ? 0 : -8)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).delay(0.5).repeatForever(autoreverses: true)) {
                animated.value = true
            }
        }
    }
}

/// NBar's mark moving next to the system icons.
private struct PlacementIllustration: View {
    @StateObject private var animated = ViewState(false)
    private var placed: Bool { animated.value }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .frame(width: 380, height: 30)
            HStack(spacing: 10) {
                Capsule().fill(.black).frame(width: 90, height: 30)
                Image(systemName: "chevron.left.2")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer().frame(width: placed ? 120 : 0)
                Image(nsImage: BrandMark.templateImage(pointSize: 15))
                    .renderingMode(.template)
                    .foregroundStyle(Color.accentColor)
                Spacer().frame(width: placed ? 0 : 120)
                Text("拼")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 4)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary.opacity(0.6)))
                Image(systemName: "wifi").font(.system(size: 12))
                Image(systemName: "battery.75percent").font(.system(size: 13))
            }
            .foregroundStyle(Color.primary.opacity(0.7))
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).delay(0.4).repeatForever(autoreverses: true)) {
                animated.value = true
            }
        }
    }
}
