import AppKit

/// A plain-text summary for bug reports. It lists app names and menu bar
/// geometry, nothing from the apps' menus or windows.
enum Diagnostics {
    @MainActor
    static func report(model: AppModel) -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var lines = [
            "NBar \(Bundle.main.shortVersion) (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))",
            "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion), \(machineModel())",
            "Accessibility: \(model.isAuthorized ? "granted" : "missing")",
            "Collapse: \(model.preferences.hidesOriginalItems ? "on" : "off"), display mode \(model.preferences.displayMode.rawValue), state \(model.hiderState)",
            "Items: \(model.items.count) (\(model.keptVisibleIDs.count) in the menu bar)"
        ]
        for display in MenuBarDisplay.all() {
            let snapshot = model.accessibility.menuBarSnapshot(on: display.bounds)
            let drawn = snapshot.containers.filter(\.isDrawn).count
            lines.append(
                "Display \(display.id): \(Int(display.bounds.width))×\(Int(display.bounds.height)) at \(Int(display.bounds.minX)),\(Int(display.bounds.minY)), "
                    + "notch \(display.notchMaxX.map { "\(Int($0))" } ?? "none"), "
                    + "\(snapshot.containers.count) items, \(drawn) drawn, overflow \(snapshot.overflowButtonFrame.map { "at \(Int($0.minX))" } ?? "none")"
            )
        }
        lines.append("Apps: " + model.items.map(\.ownerName).joined(separator: ", "))
        return lines.joined(separator: "\n")
    }

    private static func machineModel() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }
}
