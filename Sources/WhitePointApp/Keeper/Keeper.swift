import AppKit
import WhitePointCore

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
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let keeper = Unmanaged<Keeper>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.async { MainActor.assumeIsolated { keeper.scheduleApply() } }
            },
            WhitePoint.changeNotification as CFString, nil, .deliverImmediately
        )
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
        try? WhitePoint.restoreStock()
    }

    /// Applies now and again shortly after, so it lands after universalaccessd's own update for the same event.
    func scheduleApply() {
        applyNow()
        pending.forEach { $0.cancel() }
        pending = [0.3, 1.5].map { delay in
            let item = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.applyNow() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            return item
        }
    }

    private func applyNow() {
        do {
            try WhitePoint.apply()
        } catch {
            NSLog("WhitePoint: %@", "\(error)")
        }
        onChange?()
    }
}
