import AppKit

// A tiny app with one status item, used by the end-to-end checks to see
// whether a newly started app's icon collapses into NBar.
final class HelperDelegate: NSObject, NSApplicationDelegate {
    var item: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item?.button?.title = "E2E"
    }
}

let app = NSApplication.shared
let delegate = HelperDelegate()
app.delegate = delegate
app.run()
