import Testing
@testable import WhitePointCore

private let identity: [Float] = [1, 0, 0, 0, 1, 0, 0, 0, 1]

private func scale(_ reduction: Double, gain: Double = 1) -> Float {
    Formula.adjustment(matrix: identity, gain: gain, reduction: reduction, invertColors: false, grayscale: false).scale
}

@Suite struct FormulaTests {
    // Values from backboardd: scale = 0.05 + 0.95 * (1 - intensity).
    @Test(arguments: [(0.25, 0.7625), (0.5, 0.525), (0.8, 0.24), (1.0, 0.05)])
    func matchesAppleAtSliderPoints(intensity: Double, expected: Double) {
        #expect(abs(Double(scale(intensity)) - expected) < 1e-6)
    }

    @Test func offLeavesTheScreenAlone() {
        let result = Formula.adjustment(matrix: identity, gain: 1, reduction: 0, invertColors: false, grayscale: false)
        #expect(result == Formula.Adjustment(matrix: identity, scale: 1))
    }

    @Test func tinyReductionsAreIgnoredLikeOnIOS() {
        #expect(scale(0.00005) == 1)
    }

    @Test func aDimmerFilterGainWinsOverReduceWhitePoint() {
        // 25% intensity would give 0.7625, but the filter is already at 0.3: iOS keeps the dimmer one.
        #expect(abs(scale(0.25, gain: 0.3) - 0.3) < 1e-6)
    }

    @Test func scaleNeverDropsBelowFivePercentOrRisesAboveOne() {
        #expect(scale(0, gain: 0.01) == 0.05)
        #expect(scale(0, gain: 3) == 1)
        #expect(scale(0, gain: .nan) == 0.05)
    }

    @Test func invertColorsBrightensTheDiagonalInsteadOfScaling() {
        let matrix: [Float] = [0.9, 0.1, 0, 0.2, 0.8, 0, 0, 0.3, 0.7]
        let result = Formula.adjustment(matrix: matrix, gain: 1, reduction: 0.8, invertColors: true, grayscale: false)
        #expect(result.scale == 1)
        let expected: [Float] = [0.9 + 0.24, 0.1, 0, 0.2, 0.8 + 0.24, 0, 0, 0.3, 0.7 + 0.24]
        for (got, want) in zip(result.matrix, expected) { #expect(abs(got - want) < 1e-6) }
    }

    @Test func invertWithGrayscaleRaisesEveryEntry() {
        let gray: [Float] = Array(repeating: 1.0 / 3, count: 9)
        let result = Formula.adjustment(matrix: gray, gain: 1, reduction: 1, invertColors: true, grayscale: true)
        #expect(result.scale == 1)
        for value in result.matrix { #expect(abs(value - (1.0 / 3 + 0.05)) < 1e-6) }
    }
}
