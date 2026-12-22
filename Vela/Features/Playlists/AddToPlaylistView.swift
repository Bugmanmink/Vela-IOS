import SwiftUI

/// Picks a playlist for one song.
struct AddToPlaylistView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let track: Track

    @State private var isNamingPlaylist = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Button("New Playlist…", systemImage: "plus") {
                    newName = ""
                    isNamingPlaylist = true
                }
                ForEach(model.library.playlists) { playlist in
                    let isAlreadyThere = playlist.trackIDs.contains(track.id)
                    Button {
                        model.attempt { try model.library.add([track.id], toPlaylist: playlist.id) }
                        dismiss()
                    } label: {
                        HStack {
                            PlaylistRow(playlist: playlist)
                            if isAlreadyThere {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("Already in this playlist")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isAlreadyThere)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("New Playlist", isPresented: $isNamingPlaylist) {
                TextField("Name", text: $newName)
                Button("Create") {
                    model.attempt { try model.library.createPlaylist(name: newName, trackIDs: [track.id]) }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("“\(track.title)” will be its first song.")
            }
        }
        .presentationDetents([.medium, .large])
    }
}
