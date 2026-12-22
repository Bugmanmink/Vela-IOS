import SwiftUI
import UIKit

/// The current cover, blurred until only its colors are left.
struct AmbientBackground: View {
    @Environment(AppModel.self) private var model
    let artwork: ArtworkReference?

    private struct Backdrop: Equatable {
        var artwork: ArtworkReference?
        var image: UIImage?
        var palette = ArtworkPalette.fallback
    }

    @State private var backdrop = Backdrop()

    var body: some View {
        ZStack {
            Color(backdrop.palette.background)
            if let image = backdrop.image {
                // The overlay keeps the image from stretching the screen's layout.
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .blur(radius: 70, opaque: true)
                    .saturation(1.35)
                    .opacity(0.65)
                    .id(backdrop.artwork)
                    .transition(.opacity)
            }
            // Keeps white text readable even over a white cover.
            LinearGradient(
                colors: [.black.opacity(0.42), .black.opacity(0.60)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: artwork) {
            var next = Backdrop(artwork: artwork)
            if let artwork {
                // The blur hides all detail, so a tiny image looks the same and costs far less.
                next.image = await model.artworkStore.image(for: artwork, maximumPixelSize: 96)
                next.palette = await model.artworkStore.palette(for: artwork) ?? .fallback
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.8)) { backdrop = next }
        }
    }
}
