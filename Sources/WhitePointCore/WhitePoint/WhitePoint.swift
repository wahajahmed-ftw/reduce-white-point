import CPrivateAPI
import Foundation
import notify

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

    nonisolated(unsafe) static let defaults: UserDefaults = {
        let domain = "dev.wahajahmed.WhitePoint"
        return Bundle.main.bundleIdentifier == domain ? .standard : UserDefaults(suiteName: domain)!
    }()
    static let settingsChangedNotification = "dev.wahajahmed.WhitePoint.settingsChanged"

    public static var isEnabled: Bool {
        get { defaults.bool(forKey: "enabled") }
        set { defaults.set(newValue, forKey: "enabled"); settingsChanged() }
    }

    public static var intensity: Double {
        get {
            let object = defaults.object(forKey: "intensity")
            let stored = object as? Double ?? (object as? String).flatMap(Double.init) ?? Formula.defaultIntensity
            let range = Formula.intensityRange
            return stored.isNaN ? Formula.defaultIntensity : min(max(stored, range.lowerBound), range.upperBound)
        }
        set { defaults.set(newValue, forKey: "intensity"); settingsChanged() }
    }

    public static var changeNotifications: [String] {
        [settingsChangedNotification, String(cString: wp_filter_notification())]
    }

    private static func settingsChanged() {
        defaults.synchronize()
        notify_post(settingsChangedNotification)
    }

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

    @discardableResult
    public static func apply() throws -> Formula.Adjustment {
        guard isAvailable else { throw Unavailable() }
        let adjustment = currentAdjustment()
        try send(adjustment)
        return adjustment
    }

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
