import SwiftUI

/// The current cover's colors, drifting slowly behind the player.
struct AmbientBackground: View {
    @Environment(AppModel.self) private var model
    let artwork: ArtworkReference?

    @State private var palette = ArtworkPalette.fallback

    var body: some View {
        ZStack {
            Color(palette.background)
            DriftingMesh(colors: palette.meshColors.map { Color($0) })
                // A new identity makes the old colors fade out while the new ones fade in.
                .id(palette)
                .transition(.opacity)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: artwork) {
            var next = ArtworkPalette.fallback
            if let artwork, let found = await model.artworkStore.palette(for: artwork) {
                next = found
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.8)) { palette = next }
        }
    }
}

private struct DriftingMesh: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let colors: [Color]

    var body: some View {
        // The movement is slow enough that 20 frames a second looks smooth and saves battery.
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
            MeshGradient(
                width: 3,
                height: 3,
                points: MeshDrift.points(at: context.date.timeIntervalSinceReferenceDate),
                colors: colors
            )
        }
    }
}
