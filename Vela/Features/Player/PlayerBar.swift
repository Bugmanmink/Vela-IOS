import SwiftUI

/// The player controls for this first build. They cover everything the audio engine does, so it
/// can be tested on a phone before the full Now Playing screen is built.
struct PlayerBar: View {
    @Environment(AppModel.self) private var model
    /// Follows the player, except while a finger is on the slider.
    @State private var sliderPosition: TimeInterval = 0
    @State private var isScrubbing = false

    private var player: AudioPlayerManager { model.player }

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 12) {
                header(for: track)
                scrubber
                controls
                footer(for: track)
            }
            .padding(16)
            .glassEffect(.regular, in: .rect(cornerRadius: 28, style: .continuous))
            .onChange(of: player.currentTime, initial: true) { _, time in
                if !isScrubbing { sliderPosition = time }
            }
        }
    }

    private func header(for track: Track) -> some View {
        HStack(spacing: 12) {
            ArtworkView(reference: track.artwork, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(track.artist.isEmpty ? "Unknown Artist" : track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if player.isBuffering {
                ProgressView()
            }
        }
    }

    private var scrubber: some View {
        VStack(spacing: 2) {
            Slider(value: $sliderPosition, in: 0...max(player.duration, 1)) {
                Text("Position")
            } onEditingChanged: { isEditing in
                isScrubbing = isEditing
                if !isEditing { player.seek(to: sliderPosition) }
            }
            HStack {
                Text(PlaybackTime.string(from: sliderPosition))
                Spacer()
                Text("-" + PlaybackTime.string(from: max(player.duration - sliderPosition, 0)))
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        HStack {
            controlButton(
                "Shuffle", systemImage: "shuffle", isOn: model.library.settings.isShuffleEnabled
            ) {
                player.setShuffle(!model.library.settings.isShuffleEnabled)
            }
            Spacer()
            controlButton("Previous", systemImage: "backward.fill") { player.skipToPrevious() }
                .font(.title2)
            Spacer()
            controlButton(
                player.isPlaying ? "Pause" : "Play",
                systemImage: player.isPlaying ? "pause.fill" : "play.fill"
            ) {
                player.togglePlayPause()
            }
            .font(.largeTitle)
            Spacer()
            controlButton("Next", systemImage: "forward.fill") { player.skipToNext() }
                .font(.title2)
            Spacer()
            controlButton(
                "Repeat",
                systemImage: model.library.settings.repeatMode == .one ? "repeat.1" : "repeat",
                isOn: model.library.settings.repeatMode != .off
            ) {
                player.cycleRepeatMode()
            }
        }
    }

    private func controlButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        isOn: Bool = true,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
        .accessibilityLabel(title)
    }

    private func footer(for track: Track) -> some View {
        HStack {
            if let format = track.localFile?.format {
                Label(format.summary, systemImage: format.isLossless ? "waveform" : "music.note")
            }
            Spacer()
            Label(player.outputName.isEmpty ? "iPhone" : player.outputName, systemImage: "airplayaudio")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}
