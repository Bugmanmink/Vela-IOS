import SwiftUI

struct PlaylistsView: View {
    @Environment(AppModel.self) private var model
    @State private var isCreating = false
    @State private var playlistToEdit: Playlist?
    @State private var playlistToDelete: Playlist?

    var body: some View {
        let playlists = model.library.playlists
        List {
            ForEach(playlists) { playlist in
                NavigationLink(value: playlist.id) {
                    PlaylistRow(playlist: playlist)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    // Not marked destructive, because that would hide the row before the question
                    // below has been answered.
                    Button("Delete", systemImage: "trash") { playlistToDelete = playlist }
                        .tint(.red)
                    Button("Edit", systemImage: "pencil") { playlistToEdit = playlist }
                }
            }
            .onMove { model.library.movePlaylists(fromOffsets: $0, toOffset: $1) }
        }
        .listStyle(.plain)
        .overlay {
            if playlists.isEmpty {
                ContentUnavailableView {
                    Label("No playlists yet", systemImage: "music.note.list")
                } description: {
                    Text("Make one and fill it with songs you've imported.")
                } actions: {
                    Button("New Playlist") { isCreating = true }
                        .buttonStyle(.glassProminent)
                }
            }
        }
        .navigationTitle("Playlists")
        .navigationDestination(for: UUID.self) { PlaylistDetailView(playlistID: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Playlist", systemImage: "plus") { isCreating = true }
            }
        }
        .sheet(isPresented: $isCreating) { PlaylistEditorView(playlist: nil) }
        .sheet(item: $playlistToEdit) { PlaylistEditorView(playlist: $0) }
        .modifier(DeletePlaylistAlert(playlist: $playlistToDelete))
    }
}

struct PlaylistRow: View {
    @Environment(AppModel.self) private var model
    let playlist: Playlist

    var body: some View {
        HStack(spacing: 14) {
            PlaylistCoverView(playlist: playlist, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(playlist.displayName)
                        .font(.headline)
                        .lineLimit(1)
                    if playlist.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Favorite")
                    }
                }
                Text(model.library.summary(of: playlist))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

/// Asks before deleting. The songs themselves always stay in the library.
struct DeletePlaylistAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var playlist: Playlist?
    var onDelete: @MainActor () -> Void = {}

    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onChange(of: playlist) { _, playlist in isPresented = playlist != nil }
            .onChange(of: isPresented) { _, isPresented in
                if !isPresented { playlist = nil }
            }
            .alert("Delete playlist?", isPresented: $isPresented, presenting: playlist) { playlist in
                Button("Delete", role: .destructive) {
                    model.attempt { try model.library.deletePlaylist(playlist.id) }
                    onDelete()
                }
                Button("Cancel", role: .cancel) {}
            } message: { playlist in
                Text("“\(playlist.name)” will be deleted. Its songs stay in your library.")
            }
    }
}

extension LibraryStore {
    func summary(of playlist: Playlist) -> String {
        let tracks = tracks(in: playlist)
        return PlaylistSummary.text(
            songCount: tracks.count,
            duration: tracks.reduce(0) { $0 + $1.duration }
        )
    }
}
