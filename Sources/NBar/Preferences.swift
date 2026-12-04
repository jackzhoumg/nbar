import Combine
import Foundation

/// Which display NBar collapses icons on.
///
/// A status item has one width on every display, but each display lays out
/// the menu bar separately, so NBar can only size itself for one display at
/// a time.
enum CollapseDisplayMode: String, CaseIterable, Identifiable {
    /// The display with the notch, or the main display when none has one.
    /// Other displays usually have room for every icon.
    case notchedDisplay
    /// The display the mouse is on. Both displays can collapse, but the menu
    /// bar reflows whenever the mouse settles on another display.
    case followMouse

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notchedDisplay: "只在带刘海的屏幕上收起"
        case .followMouse: "跟随鼠标所在的屏幕"
        }
    }

    var detail: String {
        switch self {
        case .notchedDisplay: "其他屏幕空间充足，照常显示所有图标。最稳定。"
        case .followMouse: "每块屏幕都能收起。鼠标移到另一块屏幕时，菜单栏会重新排列一次。"
        }
    }
}

/// NBar's settings, stored in user defaults.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let defaults: UserDefaults

    @Published var hidesOriginalItems: Bool {
        didSet { defaults.set(hidesOriginalItems, forKey: Keys.hidesOriginalItems) }
    }

    @Published var displayMode: CollapseDisplayMode {
        didSet { defaults.set(displayMode.rawValue, forKey: Keys.displayMode) }
    }

    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hidesOriginalItems = defaults.object(forKey: Keys.hidesOriginalItems) as? Bool ?? true
        displayMode = defaults.string(forKey: Keys.displayMode).flatMap(CollapseDisplayMode.init(rawValue:)) ?? .notchedDisplay
        hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
    }

    private enum Keys {
        // Kept from earlier versions so existing settings carry over.
        static let hidesOriginalItems = "hideOriginalItems"
        static let displayMode = "collapseDisplayMode"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
    }
}
