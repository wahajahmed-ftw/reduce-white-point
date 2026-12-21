public enum Formula {
    public static let intensityRange: ClosedRange<Double> = 0.25...1.0
    public static let defaultIntensity = 0.8
    public static let minimumScale: Float = 0.05

    public struct Adjustment: Equatable, Sendable {
        public var matrix: [Float]
        public var scale: Float
    }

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
        let scale = gain >= Double(minimumScale) ? Float(min(gain, 1)) : minimumScale
        return Adjustment(matrix: matrix, scale: scale)
    }
}
