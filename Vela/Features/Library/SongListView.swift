import SwiftUI

struct SongListView: View {
    @Environment(AppModel.self) private var model
    @State private var isPickingFiles = false
    @State private var pickedFiles: [URL] = []
    @State private var isShowingChecks = false
    @State private var trackForPlaylist: Track?

    private var songs: [Track] {
        model.library.tracks.sorted { $0.addedAt > $1.addedAt }
    }

    var body: some View {
        let songs = self.songs
        List {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, track in
                Button {
                    model.player.play(songs.map(\.id), startingAt: index, from: "Songs")
                } label: {
                    SongRow(
                        track: track,
                        isCurrent: track.id == model.player.currentTrackID,
                        hasAudio: model.library.hasPlayableFile(track)
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    TrackActions(track: track) { trackForPlaylist = track }
                }
                .swipeActions(edge: .trailing) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        model.deleteTracks([track.id])
                    }
                }
                .swipeActions(edge: .leading) {
                    Button("Add to Playlist", systemImage: "text.badge.plus") {
                        trackForPlaylist = track
                    }
                    .tint(.indigo)
                    Button(
                        track.isFavorite ? "Unfavorite" : "Favorite",
                        systemImage: track.isFavorite ? "star.slash" : "star"
                    ) {
                        model.attempt { try model.library.setFavorite(!track.isFavorite, trackID: track.id) }
                    }
                    .tint(.yellow)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if songs.isEmpty {
                ContentUnavailableView {
                    Label("No songs yet", systemImage: "music.note.list")
                } description: {
                    Text("Import MP3, M4A, WAV or FLAC files from the Files app.")
                } actions: {
                    Button("Import Files") { isPickingFiles = true }
                        .buttonStyle(.glassProminent)
                }
            }
        }
        .navigationTitle("Songs")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Device Checks", systemImage: "checklist") { isShowingChecks = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Import Files", systemImage: "plus") { isPickingFiles = true }
                    .disabled(model.imports.isImporting)
            }
        }
        .modifier(ImportProgressBanner())
        // The import starts once the picker has closed. A results alert can't appear before then.
        .sheet(isPresented: $isPickingFiles, onDismiss: importPickedFiles) {
            AudioDocumentPicker { urls in
                pickedFiles = urls
                isPickingFiles = false
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $isShowingChecks) {
            NavigationStack { DeviceChecksView() }
        }
        .sheet(item: $trackForPlaylist) { track in
            AddToPlaylistView(track: track)
        }
    }

    private func importPickedFiles() {
        model.imports.importFiles(pickedFiles)
        pickedFiles = []
    }
}
