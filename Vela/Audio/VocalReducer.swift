import Foundation

/// Turns down whatever is mixed equally into both channels, which is where lead vocals usually are.
///
/// It is a trick and not real vocal removal: other centered instruments get quieter too, and
/// reverb or wide backing vocals stay. Bass and kick drums are also centered, so everything below
/// the voice is put back.
struct VocalReducer {
    /// How much of the center is taken out. All of it sounds hollow and adds nothing.
    private static let strength: Float = 0.92
    private static let bassLimit = 150.0

    private var lowPass: LowPass
    private var amount: Float = 0
    /// Fades over about 50 ms, because switching at once would click.
    private let amountStep: Float

    init(sampleRate: Double) {
        lowPass = LowPass(cutoff: Self.bassLimit, sampleRate: sampleRate)
        amountStep = Float(1 / (0.05 * max(sampleRate, 1)))
    }

    /// Changes the samples in place. `stride` is 2 when left and right alternate in one buffer.
    mutating func process(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int,
        stride: Int,
        isOn: Bool
    ) {
        let target: Float = isOn ? 1 : 0
        if amount == 0, target == 0 { return }
        for frame in 0..<frameCount {
            let index = frame * stride
            let center = (left[index] + right[index]) / 2
            let removed = (center - lowPass.next(center)) * Self.strength * amount
            left[index] -= removed
            right[index] -= removed
            amount = target > amount ? min(amount + amountStep, target) : max(amount - amountStep, target)
        }
    }

    /// A second-order Butterworth low-pass filter.
    private struct LowPass {
        private let b0, b1, b2, a1, a2: Double
        private var z1 = 0.0
        private var z2 = 0.0

        init(cutoff: Double, sampleRate: Double) {
            let k = tan(.pi * cutoff / max(sampleRate, cutoff * 4))
            let norm = 1 / (1 + 2.0.squareRoot() * k + k * k)
            b0 = k * k * norm
            b1 = 2 * b0
            b2 = b0
            a1 = 2 * (k * k - 1) * norm
            a2 = (1 - 2.0.squareRoot() * k + k * k) * norm
        }

        mutating func next(_ input: Float) -> Float {
            let x = Double(input)
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return Float(y)
        }
    }
}
