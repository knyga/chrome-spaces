import AppKit
import ChromeSpacesCore

final class LauncherDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { launch() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { launch(); return false }
    private func launch() {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "ChromeSpacesProfileID") as? String,
              let path = Bundle.main.object(forInfoDictionaryKey: "ChromeSpacesAppPath") as? String else { NSApp.terminate(nil); return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open([ProfileLink.url(profileID: id)], withApplicationAt: URL(fileURLWithPath: path), configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    let alert = NSAlert(); alert.messageText = "Could not open Chrome Spaces"
                    alert.informativeText = error.localizedDescription; alert.runModal()
                }
                NSApp.terminate(nil)
            }
        }
    }
}
let app = NSApplication.shared
let delegate = LauncherDelegate()
app.delegate = delegate
app.run()
