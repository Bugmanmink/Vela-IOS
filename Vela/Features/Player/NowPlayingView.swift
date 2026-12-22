import SwiftUI

struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isShowingQueue = false
    @State private var isShowingLyrics = false
    @Namespace private var coverSpace
    @State private var trackForPlaylist: Track?
    /// Counted, because the star also changes when the next song starts and that isn't a tap.
    @State private var favoriteTaps = 0

    private var player: AudioPlayerManager { model.player }

    var body: some View {
        VStack(spacing: 20) {
            header
            if let track = player.currentTrack {
                if isShowingLyrics {
                    LyricsView(track: track)
                } else {
                    cover(for: track)
                }
                titleRow(for: track)
                PositionScrubber(track: track)
                transport
                volume
                actionStrip(for: track)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background { AmbientBackground(artwork: player.currentTrack?.artwork) }
        .sensoryFeedback(.selection, trigger: model.library.settings)
        .sensoryFeedback(.selection, trigger: isShowingLyrics)
        .sheet(isPresented: $isShowingQueue) { QueueView() }
        .sheet(item: $trackForPlaylist) { AddToPlaylistView(track: $0) }
        .modifier(PlaybackErrorAlert(isActive: true))
        .onChange(of: player.currentTrackID) { _, trackID in
            if trackID == nil { dismiss() }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                CircleIcon(systemImage: "chevron.down")
            }
            .accessibilityLabel("Close Now Playing")
            Spacer()
            VStack(spacing: 1) {
                Text("Playing from")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
                Text(player.queueTitle ?? "Your queue")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            // Balances the close button, so the title is centered.
            Color.clear.frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
    }

    // MARK: Cover and title

    /// Takes the height the controls leave over, so everything fits on a small iPhone as well.
    private func cover(for track: Track) -> some View {
        GeometryReader { geometry in
            let side = max(min(geometry.size.width, geometry.size.height), 0)
            let isRaised = player.isPlaying || reduceMotion
            ArtworkView(reference: track.artwork, size: side, cornerRadius: 28)
                .matchedGeometryEffect(id: "cover", in: coverSpace)
                .shadow(
                    color: .black.opacity(isRaised ? 0.45 : 0.25),
                    radius: isRaised ? 30 : 12,
                    y: isRaised ? 18 : 6
                )
                .scaleEffect(isRaised ? 1 : 0.88)
                .animation(.spring(duration: 0.5, bounce: 0.3), value: isRaised)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func titleRow(for track: Track) -> some View {
        HStack(spacing: 12) {
            // The cover shrinks into the title row to make room for the lyrics.
            if isShowingLyrics {
                Button {
                    toggleLyrics()
                } label: {
                    ArtworkView(reference: track.artwork, size: 52, cornerRadius: 12)
                        .matchedGeometryEffect(id: "cover", in: coverSpace)
                }
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(track.title)
                        .font(.title2.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if track.isExplicit {
                        Image(systemName: "e.square.fill")
                            .foregroundStyle(.white.opacity(0.6))
                            .accessibilityLabel("Explicit")
                    }
                }
                Text(track.displayArtist)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                model.attempt { try model.library.setFavorite(!track.isFavorite, trackID: track.id) }
                favoriteTaps += 1
            } label: {
                CircleIcon(systemImage: track.isFavorite ? "star.fill" : "star")
            }
            .accessibilityLabel(track.isFavorite ? "Unfavorite" : "Favorite")
            .sensoryFeedback(.impact, trigger: favoriteTaps)
            Menu {
                TrackActions(track: track, showsQueueActions: false) { trackForPlaylist = track }
            } label: {
                CircleIcon(systemImage: "ellipsis")
            }
            .accessibilityLabel("More")
        }
        .buttonStyle(.plain)
    }

    // MARK: Controls

    private var transport: some View {
        let settings = model.library.settings
        return HStack {
            transportButton("Shuffle", systemImage: "shuffle", isOn: settings.isShuffleEnabled) {
                player.setShuffle(!settings.isShuffleEnabled)
            }
            Spacer()
            transportButton("Previous", systemImage: "backward.fill", font: .title) {
                player.skipToPrevious()
            }
            Spacer()
            Button {
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle().fill(.white)
                    if player.isBuffering {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title)
                            .foregroundStyle(.black)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 72, height: 72)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Spacer()
            transportButton("Next", systemImage: "forward.fill", font: .title) {
                player.skipToNext()
            }
            Spacer()
            transportButton(
                "Repeat",
                systemImage: settings.repeatMode == .one ? "repeat.1" : "repeat",
                isOn: settings.repeatMode != .off
            ) {
                player.cycleRepeatMode()
            }
        }
        .buttonStyle(.plain)
    }

    /// `isOn` is only for buttons that switch something on and off.
    private func transportButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        font: Font = .title3,
        isOn: Bool? = nil,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            Image(systemName: systemImage)
                .font(font)
                .frame(width: 48, height: 48)
                .contentShape(.rect)
        }
        .foregroundStyle(.white.opacity(isOn == false ? 0.4 : 1))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn == true ? .isSelected : [])
    }

    private var volume: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill")
            SystemVolumeSlider()
                .frame(height: 30)
            Image(systemName: "speaker.wave.3.fill")
        }
        .font(.footnote)
        .foregroundStyle(.white.opacity(0.7))
    }

    private func actionStrip(for track: Track) -> some View {
        HStack {
            stripButton("Lyrics", systemImage: "quote.bubble", isOn: isShowingLyrics) { toggleLyrics() }
            stripButton("Add to Playlist", systemImage: "text.badge.plus") { trackForPlaylist = track }
            Spacer()
            HStack(spacing: 4) {
                AudioRoutePicker()
                    .frame(width: 36, height: 36)
                Text(player.outputName.isEmpty ? "iPhone" : player.outputName)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
            }
            Spacer()
            stripButton("Queue", systemImage: "list.bullet") { isShowingQueue = true }
                .overlay(alignment: .topTrailing) {
                    if model.library.settings.isAutoPlayEnabled {
                        Image(systemName: "infinity")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(6)
                            .accessibilityLabel("AutoPlay is on")
                    }
                }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .frame(height: 52)
        .glassEffect(.regular, in: .capsule)
    }

    private func toggleLyrics() {
        withAnimation(.spring(duration: 0.45, bounce: 0.15)) { isShowingLyrics.toggle() }
    }

    private func stripButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        isOn: Bool = false,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .symbolVariant(isOn ? .fill : .none)
                .frame(width: 46, height: 38)
                .background(.white.opacity(isOn ? 0.22 : 0), in: .capsule)
                .contentShape(.rect)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Its own view, so the four updates a second don't redraw the whole screen.
private struct PositionScrubber: View {
    @Environment(AppModel.self) private var model
    let track: Track

    var body: some View {
        let player = model.player
        ScrubberView(position: player.currentTime, duration: player.duration) {
            player.seek(to: $0)
        } badge: {
            if let format = track.localFile?.format {
                HStack(spacing: 5) {
                    if format.isLossless { Image(systemName: "waveform") }
                    Text(format.summary)
                }
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.white.opacity(0.13), in: .capsule)
            }
        }
    }
}

/// A round glass button face.
struct CircleIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 40, height: 40)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
    }
}
