import PhotosUI
import SwiftUI

/// Makes a new playlist, or changes the name, emoji and cover of an existing one.
struct PlaylistEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let playlist: Playlist?
    @State private var name: String
    @State private var emoji: String
    @State private var artwork: ArtworkReference?
    @State private var photo: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    init(playlist: Playlist?) {
        self.playlist = playlist
        _name = State(initialValue: playlist?.name ?? "")
        _emoji = State(initialValue: playlist?.emoji ?? "")
        _artwork = State(initialValue: playlist?.artwork)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The playlist as it would look if saved now, for the cover preview.
    private var preview: Playlist {
        Playlist(
            name: name,
            emoji: emoji.isEmpty ? nil : emoji,
            artwork: artwork,
            trackIDs: playlist?.trackIDs ?? []
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                coverSection
                detailsSection
            }
            .navigationTitle(playlist == nil ? "New Playlist" : "Edit Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(trimmedName.isEmpty || isLoadingPhoto)
                }
            }
            .onAppear { isNameFocused = playlist == nil }
            .onChange(of: emoji) { _, text in
                let single = EmojiInput.lastEmoji(in: text) ?? ""
                if single != text { emoji = single }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task { await loadCover(from: item) }
            }
        }
    }

    private var coverSection: some View {
        Section {
            VStack(spacing: 14) {
                PlaylistCoverView(playlist: preview, size: 180, cornerRadius: 24)
                    .overlay {
                        if isLoadingPhoto { ProgressView() }
                    }
                PhotosPicker("Choose Cover", selection: $photo, matching: .images)
                    .buttonStyle(.glass)
                if artwork != nil {
                    Button("Remove Cover", role: .destructive) {
                        artwork = nil
                        photo = nil
                    }
                    .buttonStyle(.borderless)
                    .font(.footnote)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    private var detailsSection: some View {
        Section {
            TextField("Name", text: $name)
                .focused($isNameFocused)
            TextField("Emoji (optional)", text: $emoji)
        } footer: {
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
        }
    }

    private func loadCover(from item: PhotosPickerItem) async {
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw ArtworkError.unreadableImage
            }
            let saved = try await model.artworkStore.save(data)
            // Ignore a slow photo if another one has been chosen since.
            guard photo == item else { return }
            artwork = saved
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        let chosenEmoji = emoji.isEmpty ? nil : emoji
        do {
            if let playlist {
                try model.library.updatePlaylistDetails(
                    playlist.id, name: name, emoji: chosenEmoji, artwork: artwork
                )
            } else {
                try model.library.createPlaylist(name: name, emoji: chosenEmoji, artwork: artwork)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
