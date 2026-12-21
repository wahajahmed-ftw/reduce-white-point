import AppKit
import OSLog
import WhitePointCore

private let log = Logger(subsystem: "dev.wahajahmed.WhitePoint", category: "keeper")

/// Keeps the screen in step with the setting.
///
/// WindowServer forgets the scale whenever universalaccessd re-sends Color Filters (it never sends a scale),
/// and display or wake events can do the same. Keeper re-applies after each of those, plus a slow
/// safety-net timer for changes no notification announces.
@MainActor
final class Keeper {
    var onChange: (() -> Void)?
    private var pending: [DispatchWorkItem] = []
    private var timer: Timer?
    private var mayBeDimmed = true

    /// Invert Colors and grayscale change Apple's formula, and universalaccessd re-sends its matrix after them.
    /// Which centre they are posted on was not confirmed, so both are watched.
    private static let accessibilityNotifications = [
        "com.apple.universalaccess.screenPolarityDidChange",
        "com.apple.universalaccess.screenGrayscaleDidChange",
    ]

    func start() {
        for name in WhitePoint.changeNotifications + Self.accessibilityNotifications {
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
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] =
            Self.accessibilityNotifications.map { (DistributedNotificationCenter.default(), Notification.Name($0)) } + [
                (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
                (workspace, NSWorkspace.didWakeNotification),
                (workspace, NSWorkspace.screensDidWakeNotification),
                (workspace, NSWorkspace.sessionDidBecomeActiveNotification),
            ]
        for (center, name) in events {
            // The app lives until it quits, so these observers are never removed.
            _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleApply() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyNow() }
        }
        applyNow()
    }

    /// Restores the stock screen. Called on quit so nothing stays dimmed without the app to look after it.
    func stop() {
        guard let timer else { return }  // never started, e.g. a second copy quitting at launch
        timer.invalidate()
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
        defer { onChange?() }
        let enabled = WhitePoint.isEnabled
        guard enabled || mayBeDimmed else { return }
        do {
            let adjustment = try WhitePoint.apply()
            mayBeDimmed = enabled
            log.info("applied scale \(adjustment.scale, privacy: .public)")
        } catch {
            log.error("\(String(describing: error), privacy: .public)")
        }
    }
}
