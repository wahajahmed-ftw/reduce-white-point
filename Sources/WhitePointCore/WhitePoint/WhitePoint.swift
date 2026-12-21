import CPrivateAPI

/// Reads and writes Apple's own Reduce White Point preference and pushes the result to WindowServer,
/// the way backboardd does on iOS.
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

    /// Apple's on/off switch (MediaAccessibility display-filter category 3, type 0x80).
    public static var isEnabled: Bool {
        get { wp_rwp_enabled() }
        set { wp_set_rwp_enabled(newValue) }
    }

    /// Apple's intensity, 0.25...1.0. Values outside the range are clamped, as the iOS slider does.
    public static var intensity: Double {
        get { wp_rwp_intensity() }
        set { wp_set_rwp_intensity(newValue.clamped(to: Formula.intensityRange)) }
    }

    /// Darwin notification meaning "apply again": it fires when Reduce White Point is switched or its
    /// intensity changes (from any process), and when Color Filters change, after which universalaccessd
    /// re-sends its matrix without a scale.
    public static var changeNotification: String { String(cString: wp_filter_notification()) }

    /// What the screen should show right now, from Apple's preferences.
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

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
