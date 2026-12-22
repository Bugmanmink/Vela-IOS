import SwiftUI

/// The progress bar with its times and a badge between them.
struct ScrubberView<Badge: View>: View {
    let position: TimeInterval
    let duration: TimeInterval
    let onSeek: @MainActor (TimeInterval) -> Void
    @ViewBuilder let badge: Badge

    @State private var dragStart: TimeInterval?
    @State private var dragPosition: TimeInterval?
    /// Counts how often a drag has reached either end, to play a tap each time.
    @State private var edgeHits = 0

    private var shownPosition: TimeInterval { dragPosition ?? position }

    var body: some View {
        VStack(spacing: 6) {
            bar
            HStack {
                Text(PlaybackTime.string(from: shownPosition))
                    .frame(maxWidth: .infinity, alignment: .leading)
                badge
                Text("-" + PlaybackTime.string(from: max(duration - shownPosition, 0)))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.7))
        }
        .sensoryFeedback(.impact(weight: .light), trigger: edgeHits)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(
            "\(PlaybackTime.string(from: shownPosition)) of \(PlaybackTime.string(from: duration))"
        )
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSeek(min(position + 15, duration))
            case .decrement: onSeek(max(position - 15, 0))
            @unknown default: break
            }
        }
    }

    private var bar: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let progress = duration > 0 ? min(max(shownPosition / duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(.white.opacity(0.22))
                Rectangle()
                    .fill(.white)
                    .frame(width: width * progress)
            }
            .frame(height: dragPosition == nil ? 6 : 12)
            .clipShape(.capsule)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(drag(width: width))
        }
        .frame(height: 28)
        .animation(.spring(duration: 0.25), value: dragPosition == nil)
    }

    /// Moves relative to where the song was, so touching the bar never makes it jump.
    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard duration > 0, width > 0 else { return }
                let start = dragStart ?? position
                dragStart = start
                let target = min(max(start + value.translation.width / width * duration, 0), duration)
                let isAtEdge = target == 0 || target == duration
                if isAtEdge, dragPosition != target, value.translation.width != 0 { edgeHits += 1 }
                dragPosition = target
            }
            .onEnded { value in
                if let dragPosition, value.translation.width != 0 { onSeek(dragPosition) }
                dragStart = nil
                dragPosition = nil
            }
    }
}
