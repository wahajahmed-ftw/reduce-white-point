import AppKit
import Carbon.HIToolbox
import WhitePointCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let keeper = Keeper()
    private var menu: Menu?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard WhitePoint.isAvailable else {
            let alert = NSAlert()
            alert.messageText = "WhitePoint can't run on this version of macOS"
            alert.informativeText = WhitePoint.Unavailable().description
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let menu = Menu()
        self.menu = menu
        keeper.onChange = { [weak menu] in menu?.refresh() }
        keeper.start()
        // ⌃⌥⌘W toggles from anywhere, like the iPhone's Accessibility Shortcut.
        hotKey = HotKey(keyCode: kVK_ANSI_W, modifiers: controlKey | optionKey | cmdKey) { [weak menu] in
            MainActor.assumeIsolated { menu?.toggle() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        keeper.stop()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
