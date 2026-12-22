import SwiftUI

/// Lyrics for the current song, in the space the cover normally fills.
struct LyricsView: View {
    @Environment(AppModel.self) private var model
    let track: Track

    /// Changes to try a failed lookup again.
    @State private var attempt = 0

    private struct Request: Equatable {
        let trackID: UUID
        let attempt: Int
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomTrailing) { SingButton() }
            .task(id: Request(trackID: track.id, attempt: attempt)) {
                await model.lyrics.load(track)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.lyrics.state {
        case .loading:
            ProgressView().tint(.white)
        case .loaded(let found):
            switch found.lyrics {
            case .synced(let lyrics):
                SyncedLyricsView(lyrics: lyrics, source: found.source)
                    .id(track.id)
            case .plain(let text):
                PlainLyricsView(text: text, source: found.source)
            case .instrumental:
                message(Text("This song is instrumental"), systemImage: "pianokeys")
            }
        case .unavailable:
            message(Text("No lyrics found for this song"), systemImage: "quote.bubble")
        case .failed(let reason):
            VStack(spacing: 14) {
                message(Text(reason), systemImage: "wifi.exclamationmark")
                Button("Try Again") { attempt += 1 }
                    .buttonStyle(.glass)
            }
        }
    }

    private func message(_ text: Text, systemImage: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.largeTitle)
            text
                .font(.headline)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.7))
    }
}

private struct PlainLyricsView: View {
    let text: String
    let source: FoundLyrics.Source

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("These lyrics aren't synced to the music.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                Text(text)
                    .font(.title3.weight(.semibold))
                    .lineSpacing(6)
                LyricsCredit(source: source)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 24)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .mask { LyricsFade() }
    }
}

struct LyricsCredit: View {
    let source: FoundLyrics.Source

    var body: some View {
        Text(source == .lrclib ? "Lyrics from LRCLIB" : "Lyrics from the audio file")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.5))
    }
}

/// Lets lyrics melt away at the top and bottom instead of being cut off.
struct LyricsFade: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.10),
                .init(color: .black, location: 0.82),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Turns the vocals down so you can sing along.
private struct SingButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        VStack(alignment: .trailing, spacing: 6) {
            if player.isVocalReductionOn, player.isVocalReductionUnavailable {
                Text("Not available for this song")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
            Button {
                player.setVocalReduction(!player.isVocalReductionOn)
            } label: {
                Image(systemName: "music.mic")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(player.isVocalReductionOn ? .black : .white)
                    .frame(width: 46, height: 46)
                    .contentShape(.circle)
                    .background(.white.opacity(player.isVocalReductionOn ? 0.92 : 0), in: .circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sing")
            .accessibilityHint("Turns the vocals down")
            .accessibilityAddTraits(player.isVocalReductionOn ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: player.isVocalReductionOn)
        }
    }
}
