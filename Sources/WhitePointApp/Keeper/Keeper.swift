import AppKit
import OSLog
import WhitePointCore

private let log = Logger(subsystem: "dev.wahajahmed.WhitePoint", category: "keeper")

@MainActor
final class Keeper {
    var onChange: (() -> Void)?
    private var pending: [DispatchWorkItem] = []
    private var timer: Timer?
    private var mayBeDimmed = true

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
            _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleApply() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyNow() }
        }
        applyNow()
    }

    func stop() {
        guard let timer else { return }
        timer.invalidate()
        pending.forEach { $0.cancel() }
        do {
            try WhitePoint.restoreStock()
            log.info("restored stock screen")
        } catch {
            log.error("\(String(describing: error), privacy: .public)")
        }
    }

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
