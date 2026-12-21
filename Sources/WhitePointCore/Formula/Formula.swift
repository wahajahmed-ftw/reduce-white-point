/// Apple's Reduce White Point maths, copied from iOS backboardd:
/// `-[AXBDisplayFilterManager _applyMatrixFilter:whitePointReduction:displayType:]` (iOS 18.2 and 26.1).
/// See research/FINDINGS.md for the decompiled source and the measurement that backs it up.
public enum Formula {
    /// The iOS slider runs from 25% to 100%.
    public static let intensityRange: ClosedRange<Double> = 0.25...1.0
    /// iOS and macOS both default to 80%.
    public static let defaultIntensity = 0.8
    /// White never drops below 5% of its normal light output.
    public static let minimumScale: Float = 0.05

    /// What WindowServer should get: the accessibility colour matrix (3x3, row-major) and its scale.
    public struct Adjustment: Equatable, Sendable {
        public var matrix: [Float]
        public var scale: Float
    }

    /// - Parameters:
    ///   - matrix: the current Color Filters matrix (identity when no filter is on).
    ///   - gain: the filter's own gain, 1.0 unless a brightness filter is active.
    ///   - reduction: 0 when Reduce White Point is off, otherwise its intensity (0.25...1.0).
    ///   - invertColors: Invert Colors is on. iOS then brightens the matrix instead of lowering the scale,
    ///     because inversion runs after the matrix.
    ///   - grayscale: grayscale is on (only matters together with `invertColors`).
    public static func adjustment(
        matrix: [Float], gain: Double, reduction: Double, invertColors: Bool, grayscale: Bool
    ) -> Adjustment {
        precondition(matrix.count == 9, "expected a 3x3 matrix")
        var matrix = matrix
        var gain = gain
        if reduction > 0.0001 {
            if invertColors {
                if grayscale {
                    matrix = matrix.map { Float(Double($0) + reduction * 0.05) }
                } else {
                    for i in [0, 4, 8] { matrix[i] = Float(Double(matrix[i]) + reduction * 0.3) }
                }
            } else if 1 - reduction < gain {
                gain = (1 - reduction) * 0.95 + 0.05
            }
        }
        // Same comparison order as backboardd, so a NaN gain also lands on the floor.
        let scale = gain >= Double(minimumScale) ? Float(min(gain, 1)) : minimumScale
        return Adjustment(matrix: matrix, scale: scale)
    }
}
