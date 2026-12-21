import AppKit
import Carbon.HIToolbox
import WhitePointCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let keeper = Keeper()
    private var menu: Menu?
    private var hotKey: HotKey?
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let me = NSRunningApplication.current
        if NSRunningApplication.runningApplications(withBundleIdentifier: me.bundleIdentifier ?? "")
            .contains(where: { $0 != me }) {
            NSApp.terminate(nil)
            return
        }
        guard WhitePoint.isAvailable else {
            let alert = NSAlert()
            alert.messageText = "WhitePoint can't run on this version of macOS"
            alert.informativeText = WhitePoint.Unavailable().description
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let menu = Menu()
        self.menu = menu
        keeper.onChange = { [weak menu] in menu?.refresh() }
        keeper.start()
        signal(SIGTERM, SIG_IGN)
        terminationSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminationSignal?.setEventHandler { NSApp.terminate(nil) }
        terminationSignal?.resume()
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
