import SwiftUI

/// The small player above the tab bar. Tapping it opens Now Playing.
struct MiniPlayerView: View {
    @Environment(AppModel.self) private var model
    let onExpand: @MainActor () -> Void

    var body: some View {
        let player = model.player
        if let track = player.currentTrack {
            HStack(spacing: 4) {
                Button {
                    onExpand()
                } label: {
                    HStack(spacing: 10) {
                        ArtworkView(reference: track.artwork, size: 32, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(track.title)
                                .font(.subheadline.weight(.semibold))
                            Text(track.displayArtist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .accessibilityHint("Opens Now Playing")

                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        MiniProgressRing()
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.footnote)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                Button {
                    player.skipToNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .frame(width: 40, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Next")
            }
            .buttonStyle(.plain)
            .padding(.leading, 14)
            .padding(.trailing, 8)
        } else {
            Text("Nothing playing")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Its own view, so the four updates a second redraw this ring and nothing else.
private struct MiniProgressRing: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        let progress = player.duration > 0 ? min(player.currentTime / player.duration, 1) : 0
        ZStack {
            Circle()
                .stroke(.primary.opacity(0.18), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }
}
