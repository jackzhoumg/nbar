import AppKit
import SwiftUI

// Renders NBar's interface offscreen with sample data, for the README.
// Usage: make screenshots
func icon(_ name: String) -> NSImage {
    let path = ["/Applications/\(name).app", "/System/Applications/\(name).app", "\(NSHomeDirectory())/Applications/\(name).app"].first { FileManager.default.fileExists(atPath: $0) }
    return path.map { NSWorkspace.shared.icon(forFile: $0) } ?? NSWorkspace.shared.icon(for: .application)
}
func item(_ id: String, _ name: String, _ app: String, _ subtitle: String = "") -> StatusBarItem {
    StatusBarItem(id: id, ownerPID: 1, bundleIdentifier: id, ownerName: name, title: name, subtitle: subtitle, icon: icon(app))
}
func render(_ view: some View, size: NSSize, appearance: NSAppearance.Name, to path: String, background: NSColor? = nil) {
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: appearance)
    let container = NSView(frame: host.frame)
    container.wantsLayer = true
    container.layer?.backgroundColor = (background ?? (appearance == .darkAqua ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.96, alpha: 1))).cgColor
    container.layer?.cornerRadius = 16
    container.addSubview(host)
    window.contentView = container
    container.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    let rep = container.bitmapImageRepForCachingDisplay(in: container.bounds)!
    container.cacheDisplay(in: container.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    let model = AppModel(accessibility: AccessibilityService(), preferences: Preferences(defaults: UserDefaults(suiteName: "nbar.preview")!))
    let items = [
        item("wechat", "微信", "WeChat", "29 条未读"),
        item("chrome", "Google Chrome", "Google Chrome", "Open Gemini in Chrome"),
        item("cursor", "Cursor", "Cursor"),
        item("baidu", "百度网盘", "BaiduNetdisk"),
        item("orb", "OrbStack", "OrbStack"),
        item("rect", "Rectangle", "Rectangle"),
        item("wps", "WPS Office", "wpsoffice"),
        item("mono", "MonoProxyMac", "MonoProxyMac", "已连接"),
    ]
    model.loadPreview(items: items, keptVisible: ["mono"], state: .concealing)
    let mode = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "panel"
    for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        switch mode {
        case "panel":
            render(ContentView(model: model, closePanel: {}).frame(height: 520), size: NSSize(width: 340, height: 520), appearance: look, to: "/tmp/nbar-ui-panel-\(name).png")
        case "banner":
            model.loadPreview(items: items, keptVisible: [], state: .nothingToHide)
            render(ContentView(model: model, closePanel: {}).frame(height: 300), size: NSSize(width: 340, height: 300), appearance: look, to: "/tmp/nbar-ui-banner-\(name).png")
        case "onboarding":
            for step in [OnboardingStep.welcome, .placement, .done] {
                model.loadPreview(items: items, keptVisible: [], state: .nothingToHide)
                render(OnboardingView(model: model, initialStep: step, finish: {}), size: NSSize(width: 560, height: 460), appearance: look, to: "/tmp/nbar-ui-onb-\(step.rawValue)-\(name).png")
            }
        case "settings":
            model.loadPreview(items: items, keptVisible: [], state: .concealing)
            for tab in 0...2 {
                render(SettingsView(model: model, preferences: model.preferences, initialTab: tab), size: NSSize(width: 520, height: 420), appearance: look, to: "/tmp/nbar-ui-set-\(tab)-\(name).png")
            }
        default: break
        }
    }
}
