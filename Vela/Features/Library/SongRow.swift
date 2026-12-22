import SwiftUI

/// One song in a list.
struct SongRow: View {
    let track: Track
    let isCurrent: Bool
    let hasAudio: Bool

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(reference: track.artwork, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                    if track.isExplicit {
                        Image(systemName: "e.square.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Explicit")
                    }
                }
                Text(track.displayArtist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if track.isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Favorite")
            }
            if !hasAudio {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("No audio file")
            }
        }
        .contentShape(.rect)
        .opacity(hasAudio ? 1 : 0.5)
    }
}

/// The actions for one song, used in menus.
struct TrackActions: View {
    @Environment(AppModel.self) private var model
    let track: Track
    var showsQueueActions = true
    let addToPlaylist: @MainActor () -> Void

    var body: some View {
        if showsQueueActions {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                model.player.playNext([track.id])
            }
            Button("Add to Queue", systemImage: "text.append") {
                model.player.addToQueue([track.id])
            }
        }
        Button("Add to Playlist", systemImage: "text.badge.plus") { addToPlaylist() }
        Button(
            track.isFavorite ? "Unfavorite" : "Favorite",
            systemImage: track.isFavorite ? "star.slash" : "star"
        ) {
            model.attempt { try model.library.setFavorite(!track.isFavorite, trackID: track.id) }
        }
        if let file = track.localFile {
            ShareLink("Share Song File", item: model.library.locations.audioFile(named: file.fileName))
        }
    }
}

extension Track {
    var displayArtist: String { artist.isEmpty ? "Unknown Artist" : artist }
}
