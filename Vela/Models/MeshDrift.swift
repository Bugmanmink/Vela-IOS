import Foundation

/// Positions for a 3 by 3 mesh that breathes slowly. The corners stay put and the edges only slide
/// along their own side, so the mesh always covers the whole screen.
enum MeshDrift {
    static func points(at time: TimeInterval) -> [SIMD2<Float>] {
        // Different lengths, so the pattern takes a very long time to repeat.
        func wave(_ period: Double, _ phase: Double) -> Float {
            Float(sin((time.truncatingRemainder(dividingBy: period) / period + phase) * 2 * .pi))
        }
        let top: Float = 0.5 + 0.18 * wave(23, 0)
        let left: Float = 0.5 + 0.16 * wave(27, 0.3)
        let centerX: Float = 0.5 + 0.22 * wave(21, 0.6)
        let centerY: Float = 0.5 + 0.18 * wave(29, 0.1)
        let right: Float = 0.5 + 0.16 * wave(25, 0.8)
        let bottom: Float = 0.5 + 0.18 * wave(30, 0.5)
        return [
            SIMD2(0, 0), SIMD2(top, 0), SIMD2(1, 0),
            SIMD2(0, left), SIMD2(centerX, centerY), SIMD2(1, right),
            SIMD2(0, 1), SIMD2(bottom, 1), SIMD2(1, 1),
        ]
    }
}
