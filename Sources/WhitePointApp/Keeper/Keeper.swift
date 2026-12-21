import AppKit
import OSLog
import WhitePointCore

private let log = Logger(subsystem: "dev.wahajahmed.WhitePoint", category: "keeper")

/// Keeps the screen in step with Apple's preference.
///
/// WindowServer forgets the scale whenever universalaccessd re-sends Color Filters (it never sends a scale),
/// and display or wake events can do the same. Keeper re-applies after each of those, plus a slow
/// safety-net timer for changes no notification announces.
@MainActor
final class Keeper {
    var onChange: (() -> Void)?
    private var pending: [DispatchWorkItem] = []
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    func start() {
        for name in WhitePoint.changeNotifications {
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                Unmanaged.passUnretained(self).toOpaque(),
                { _, observer, _, _, _ in
                    guard let observer else { return }
                    let keeper = Unmanaged<Keeper>.fromOpaque(observer).takeUnretainedValue()
                    DispatchQueue.main.async { MainActor.assumeIsolated { keeper.scheduleApply() } }
                },
                name as CFString, nil, .deliverImmediately
            )
        }
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (center, NSApplication.didChangeScreenParametersNotification),
            (workspace, NSWorkspace.didWakeNotification),
            (workspace, NSWorkspace.screensDidWakeNotification),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification),
        ]
        for (center, name) in events {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleApply() }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if WhitePoint.isEnabled { self?.applyNow() }
            }
        }
        applyNow()
    }

    /// Restores the stock screen. Called on quit so nothing stays dimmed without the app to look after it.
    func stop() {
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        timer?.invalidate()
        pending.forEach { $0.cancel() }
        do {
            try WhitePoint.restoreStock()
            log.info("restored stock screen")
        } catch {
            log.error("\(String(describing: error), privacy: .public)")
        }
    }

    /// Applies now and again shortly after, so the last one lands after universalaccessd's own update
    /// for the same event (measured at 0.22–0.3 s after a Color Filters notification).
    func scheduleApply() {
        applyNow()
        pending.forEach { $0.cancel() }
        pending = [0.35, 0.7, 1.5].map { delay in
            let item = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.applyNow() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            return item
        }
    }

    private func applyNow() {
        do {
            let adjustment = try WhitePoint.apply()
            log.info("applied scale \(adjustment.scale, privacy: .public)")
        } catch {
            log.error("\(String(describing: error), privacy: .public)")
        }
        onChange?()
    }
}
