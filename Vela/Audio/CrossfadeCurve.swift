import Foundation

enum CrossfadeCurve {
    /// Volumes for each song at a point in the fade, from 0 to 1. This curve keeps the overall
    /// loudness steady, where a straight line would dip in the middle.
    static func volumes(at progress: Double) -> (outgoing: Float, incoming: Float) {
        let angle = min(max(progress, 0), 1) * .pi / 2
        return (Float(cos(angle)), Float(sin(angle)))
    }
}
