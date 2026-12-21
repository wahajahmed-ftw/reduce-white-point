import CPrivateAPI
import Foundation
import notify

/// Holds the Reduce White Point setting and pushes it to WindowServer the way backboardd does on iOS.
///
/// The setting lives in WhitePoint's own defaults, not in Apple's MediaAccessibility preference.
/// Writing Apple's preference makes universalaccessd re-send Color Filters without a scale about
/// 0.25 s later, which would flash the screen back to full brightness on every change.
public enum WhitePoint {
    public struct Unavailable: Error, CustomStringConvertible {
        public init() {}
        public var description: String {
            "This version of macOS is missing a private function WhitePoint needs (see research/FINDINGS.md)."
        }
    }

    public struct WindowServerError: Error, CustomStringConvertible {
        public let code: Int32
        public var description: String { "WindowServer refused the display adjustment (CGError \(code))." }
    }

    public static var isAvailable: Bool { wp_available() }

    /// The app's own domain, shared with the `whitepoint` CLI. Inside the app `UserDefaults(suiteName:)`
    /// returns nil for its own bundle identifier, so the app uses `.standard`, which is the same plist.
    nonisolated(unsafe) static let defaults: UserDefaults = {  // UserDefaults is thread-safe
        let domain = "dev.wahajahmed.WhitePoint"
        return Bundle.main.bundleIdentifier == domain ? .standard : UserDefaults(suiteName: domain)!
    }()
    static let settingsChangedNotification = "dev.wahajahmed.WhitePoint.settingsChanged"

    public static var isEnabled: Bool {
        get { defaults.bool(forKey: "enabled") }
        set { defaults.set(newValue, forKey: "enabled"); settingsChanged() }
    }

    /// 0.25...1.0 like the iOS slider, default 0.8. Values outside the range read as the nearest end.
    public static var intensity: Double {
        get {
            let object = defaults.object(forKey: "intensity")  // a hand-edited plist may hold a string
            let stored = object as? Double ?? (object as? String).flatMap(Double.init) ?? Formula.defaultIntensity
            let range = Formula.intensityRange
            return stored.isNaN ? Formula.defaultIntensity : min(max(stored, range.lowerBound), range.upperBound)
        }
        set { defaults.set(newValue, forKey: "intensity"); settingsChanged() }
    }

    /// Darwin notifications meaning "apply again": WhitePoint's setting changed (in any process), or
    /// Color Filters changed, after which universalaccessd re-sends its matrix without a scale.
    public static var changeNotifications: [String] {
        [settingsChangedNotification, String(cString: wp_filter_notification())]
    }

    private static func settingsChanged() {
        defaults.synchronize()  // other processes read it as soon as the notification lands
        notify_post(settingsChangedNotification)
    }

    /// What the screen should show right now.
    public static func currentAdjustment() -> Formula.Adjustment {
        let filter = wp_current_filter()
        return Formula.adjustment(
            matrix: matrix(of: filter),
            gain: filter.gain,
            reduction: isEnabled ? intensity : 0,
            invertColors: wp_invert_colors_enabled(),
            grayscale: wp_grayscale_enabled()
        )
    }

    /// Sends the current adjustment to every display. When Reduce White Point is off this sends
    /// exactly what macOS itself sends (the Color Filters matrix with scale 1).
    @discardableResult
    public static func apply() throws -> Formula.Adjustment {
        guard isAvailable else { throw Unavailable() }
        let adjustment = currentAdjustment()
        try send(adjustment)
        return adjustment
    }

    /// Puts the screen back to the stock macOS state without touching the preference.
    public static func restoreStock() throws {
        guard isAvailable else { throw Unavailable() }
        try send(Formula.Adjustment(matrix: matrix(of: wp_current_filter()), scale: 1))
    }

    private static func matrix(of filter: wp_filter) -> [Float] {
        withUnsafeBytes(of: filter.matrix) { Array($0.bindMemory(to: Float.self)) }
    }

    private static func send(_ adjustment: Formula.Adjustment) throws {
        let code = adjustment.matrix.withUnsafeBufferPointer { wp_set_adjustments($0.baseAddress, adjustment.scale) }
        if code != 0 { throw WindowServerError(code: code) }
    }
}
