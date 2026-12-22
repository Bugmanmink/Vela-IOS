import SwiftUI

/// A playlist's own cover, or one made from its songs or emoji.
struct PlaylistCoverView: View {
    @Environment(AppModel.self) private var model
    let playlist: Playlist
    let size: CGFloat
    var cornerRadius: CGFloat?

    var body: some View {
        let radius = cornerRadius ?? size * 0.14
        let covers = model.library.coverReferences(for: playlist)
        Group {
            if covers.count == 4 {
                mosaic(of: covers)
            } else if let cover = covers.first {
                ArtworkView(reference: cover, size: size, cornerRadius: 0)
            } else {
                emptyCover
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }

    private func mosaic(of covers: [ArtworkReference]) -> some View {
        let half = size / 2
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ArtworkView(reference: covers[0], size: half, cornerRadius: 0)
                ArtworkView(reference: covers[1], size: half, cornerRadius: 0)
            }
            HStack(spacing: 0) {
                ArtworkView(reference: covers[2], size: half, cornerRadius: 0)
                ArtworkView(reference: covers[3], size: half, cornerRadius: 0)
            }
        }
    }

    private var emptyCover: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(RGBColor(red: 0.30, green: 0.20, blue: 0.52)),
                    Color(RGBColor(red: 0.04, green: 0.30, blue: 0.38)),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let emoji = playlist.emoji {
                Text(emoji)
                    .font(.system(size: size * 0.45))
            } else {
                Image(systemName: "sailboat.fill")
                    .font(.system(size: size * 0.38))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
    }
}

extension LibraryStore {
    /// One cover, or four different ones for a mosaic. The first also sets the screen's color.
    func coverReferences(for playlist: Playlist) -> [ArtworkReference] {
        if let artwork = playlist.artwork { return [artwork] }
        var covers: [ArtworkReference] = []
        for track in tracks(in: playlist) {
            guard let artwork = track.artwork, !covers.contains(artwork) else { continue }
            covers.append(artwork)
            if covers.count == 4 { return covers }
        }
        return Array(covers.prefix(1))
    }
}

extension Playlist {
    var displayName: String {
        guard let emoji else { return name }
        return "\(name) \(emoji)"
    }
}
