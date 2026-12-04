import AppKit

struct StatusBarItem: Identifiable {
    let id: String
    let ownerPID: pid_t
    let bundleIdentifier: String
    let ownerName: String
    let title: String
    let subtitle: String
    let icon: NSImage
    /// Position among the owner's status items, as Accessibility lists them.
    /// Used to find the item in MenuBarAgent's layout.
    var ownerItemIndex: Int = 0

    func matches(_ query: String) -> Bool {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return true }
        return [title, subtitle, ownerName, bundleIdentifier]
            .joined(separator: " ")
            .localizedCaseInsensitiveContains(normalized)
    }
}

enum StatusItemPresentation {
    private static let genericLabels: Set<String> = [
        "menu extra", "status item", "menu bar item", "菜单栏项目", "状态项目"
    ]

    static func label(
        title: String?,
        description: String?,
        help: String?,
        ownerName: String
    ) -> String {
        for candidate in [title, description, help] {
            guard let value = cleaned(candidate) else { continue }
            if !genericLabels.contains(value.lowercased()) {
                return value
            }
        }
        return ownerName
    }

    static func subtitle(
        value: String?,
        help: String?,
        label: String,
        ownerName: String
    ) -> String {
        for candidate in [value, help] {
            guard let candidate = cleaned(candidate), candidate != label else { continue }
            return candidate
        }
        return label == ownerName ? "菜单栏项目" : ownerName
    }

    private static func cleaned(_ value: String?) -> String? {
        guard let value else { return nil }
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}
