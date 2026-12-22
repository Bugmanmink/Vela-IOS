import SwiftUI

/// Picks songs from the library for one playlist.
struct AddSongsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let playlistID: UUID

    /// In the order they were tapped, which is the order they are added.
    @State private var selection: [UUID] = []
    @State private var searchText = ""

    private var songs: [Track] {
        let sorted = model.library.tracks.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sorted }
        return sorted.filter {
            $0.title.localizedStandardContains(query) || $0.artist.localizedStandardContains(query)
        }
    }

    var body: some View {
        let songs = self.songs
        let alreadyAdded = Set(model.library.playlist(playlistID)?.trackIDs ?? [])
        NavigationStack {
            List {
                ForEach(songs) { track in
                    row(for: track, isAlreadyThere: alreadyAdded.contains(track.id))
                }
            }
            .listStyle(.plain)
            .overlay {
                if songs.isEmpty { emptyMessage }
            }
            .searchable(text: $searchText, prompt: "Title or artist")
            .navigationTitle("Add Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selection.isEmpty ? "Add" : "Add \(selection.count)") {
                        model.attempt { try model.library.add(selection, toPlaylist: playlistID) }
                        dismiss()
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
    }

    private func row(for track: Track, isAlreadyThere: Bool) -> some View {
        let isSelected = selection.contains(track.id)
        return Button {
            toggle(track.id)
        } label: {
            HStack {
                SongRow(track: track, isCurrent: false, hasAudio: model.library.hasPlayableFile(track))
                Image(systemName: isAlreadyThere || isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
        }
        .buttonStyle(.plain)
        .disabled(isAlreadyThere)
        .accessibilityAddTraits(isSelected || isAlreadyThere ? .isSelected : [])
    }

    @ViewBuilder
    private var emptyMessage: some View {
        if searchText.isEmpty {
            ContentUnavailableView(
                "No songs yet",
                systemImage: "music.note",
                description: Text("Import some files first.")
            )
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func toggle(_ id: UUID) {
        if let index = selection.firstIndex(of: id) {
            selection.remove(at: index)
        } else {
            selection.append(id)
        }
    }
}
