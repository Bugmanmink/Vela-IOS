import SwiftUI

struct PlaylistDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let playlistID: UUID

    private enum PresentedSheet: Identifiable {
        case addSongs
        case importFiles
        case edit(Playlist)
        case addToPlaylist(Track)
        case share(URL)

        var id: String {
            switch self {
            case .addSongs: "add-songs"
            case .importFiles: "import-files"
            case .edit: "edit"
            case .addToPlaylist(let track): "add-\(track.id)"
            case .share(let file): "share-\(file.path)"
            }
        }
    }

    @State private var sheet: PresentedSheet?
    @State private var pickedFiles: [URL] = []
    @State private var playlistToDelete: Playlist?
    @State private var palette = ArtworkPalette.fallback
    @State private var isExporting = false

    var body: some View {
        if let playlist = model.library.playlist(playlistID) {
            content(for: playlist)
        } else {
            ContentUnavailableView("This playlist was deleted", systemImage: "music.note.list")
        }
    }

    private func content(for playlist: Playlist) -> some View {
        let tracks = model.library.tracks(in: playlist)
        return List {
            header(for: playlist, tracks: tracks)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            if tracks.isEmpty {
                Button("Add Songs", systemImage: "plus") { sheet = .addSongs }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                row(for: track, at: index, in: playlist)
                    .listRowBackground(Color.clear)
            }
            .onMove { source, destination in
                model.attempt {
                    try model.library.moveTracks(
                        inPlaylist: playlistID, fromOffsets: source, toOffset: destination
                    )
                }
            }
            .onDelete { offsets in
                remove(offsets.map { tracks[$0] })
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background { backdrop }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarItems(for: playlist) }
        .modifier(ImportProgressBanner())
        .modifier(DeletePlaylistAlert(playlist: $playlistToDelete) { dismiss() })
        .sheet(item: $sheet, onDismiss: importPickedFiles) { sheetContent($0) }
        .task(id: model.library.coverReferences(for: playlist).first) {
            await updatePalette(for: playlist)
        }
    }

    /// The cover's main color, fading to black.
    private var backdrop: some View {
        LinearGradient(
            colors: [Color(palette.background), Color(palette.background.scaled(by: 0.55)), .black],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    // MARK: Header

    private func header(for playlist: Playlist, tracks: [Track]) -> some View {
        let updated = playlist.updatedAt.formatted(.relative(presentation: .named))
        return VStack(spacing: 6) {
            PlaylistCoverView(playlist: playlist, size: 232, cornerRadius: 26)
                .shadow(color: .black.opacity(0.35), radius: 22, y: 12)
                .padding(.bottom, 14)
            title(of: playlist)
            Text(model.library.summary(of: playlist))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
            Text("Updated \(updated)")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
            actions(for: playlist, tracks: tracks)
                .padding(.top, 14)
        }
        .padding(.vertical, 8)
    }

    private func title(of playlist: Playlist) -> some View {
        HStack(spacing: 8) {
            Text(playlist.displayName)
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
            if playlist.isFavorite {
                Image(systemName: "star.fill")
                    .foregroundStyle(.white.opacity(0.7))
                    .accessibilityLabel("Favorite")
            }
        }
    }

    private func actions(for playlist: Playlist, tracks: [Track]) -> some View {
        let hasAudio = tracks.contains { model.library.hasPlayableFile($0) }
        return HStack(spacing: 18) {
            Button {
                play(playlist, shuffled: true)
            } label: {
                HeaderIcon(systemImage: "shuffle")
            }
            .accessibilityLabel("Shuffle")

            Button {
                play(playlist, shuffled: false)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(width: 148, height: 50)
                    .background(.white, in: .capsule)
            }

            Button {
                Task { await export(playlist, tracks: tracks) }
            } label: {
                HeaderIcon(systemImage: "square.and.arrow.down")
                    .opacity(isExporting ? 0 : 1)
                    .overlay {
                        if isExporting { ProgressView() }
                    }
            }
            .disabled(isExporting)
            .accessibilityLabel("Export playlist")
        }
        // Without this, tapping anywhere in the row would press all three.
        .buttonStyle(.plain)
        .disabled(!hasAudio)
        .opacity(hasAudio ? 1 : 0.5)
    }

    // MARK: Songs

    private func row(for track: Track, at index: Int, in playlist: Playlist) -> some View {
        HStack(spacing: 4) {
            Button {
                model.player.play(playlist.trackIDs, startingAt: index, from: playlist.name)
            } label: {
                SongRow(
                    track: track,
                    isCurrent: track.id == model.player.currentTrackID,
                    hasAudio: model.library.hasPlayableFile(track)
                )
            }
            Menu {
                TrackActions(track: track) { sheet = .addToPlaylist(track) }
                Button("Remove from Playlist", systemImage: "minus.circle", role: .destructive) {
                    remove([track])
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("More")
        }
        .buttonStyle(.plain)
    }

    private func play(_ playlist: Playlist, shuffled: Bool) {
        model.player.play(playlist.trackIDs, shuffled: shuffled, from: playlist.name)
    }

    private func remove(_ tracks: [Track]) {
        model.attempt {
            try model.library.remove(Set(tracks.map(\.id)), fromPlaylist: playlistID)
        }
    }

    // MARK: Toolbar and sheets

    @ToolbarContentBuilder
    private func toolbarItems(for playlist: Playlist) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Add Songs", systemImage: "plus") {
                Button("From Your Library", systemImage: "music.note") { sheet = .addSongs }
                Button("Import Files", systemImage: "folder") { sheet = .importFiles }
                    .disabled(model.imports.isImporting)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") {
                Button("Edit Playlist", systemImage: "pencil") { sheet = .edit(playlist) }
                Button(
                    playlist.isFavorite ? "Unfavorite" : "Favorite",
                    systemImage: playlist.isFavorite ? "star.slash" : "star"
                ) {
                    model.attempt {
                        try model.library.setPlaylistFavorite(!playlist.isFavorite, playlistID: playlistID)
                    }
                }
                Button("Delete Playlist", systemImage: "trash", role: .destructive) {
                    playlistToDelete = playlist
                }
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: PresentedSheet) -> some View {
        switch sheet {
        case .addSongs:
            AddSongsView(playlistID: playlistID)
        case .importFiles:
            AudioDocumentPicker { urls in
                pickedFiles = urls
                self.sheet = nil
            }
            .ignoresSafeArea()
        case .edit(let playlist):
            PlaylistEditorView(playlist: playlist)
        case .addToPlaylist(let track):
            AddToPlaylistView(track: track)
        case .share(let file):
            ShareSheet(file: file)
                .presentationDetents([.medium, .large])
        }
    }

    private func importPickedFiles() {
        model.imports.importFiles(pickedFiles, intoPlaylist: playlistID)
        pickedFiles = []
    }

    private func export(_ playlist: Playlist, tracks: [Track]) async {
        isExporting = true
        defer { isExporting = false }
        do {
            sheet = .share(try await model.exporter.makeArchive(name: playlist.displayName, tracks: tracks))
        } catch {
            model.library.notice = error.localizedDescription
        }
    }

    private func updatePalette(for playlist: Playlist) async {
        var next = ArtworkPalette.fallback
        if let cover = model.library.coverReferences(for: playlist).first,
           let found = await model.artworkStore.palette(for: cover) {
            next = found
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.6)) { palette = next }
    }
}

private struct HeaderIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.title3.weight(.semibold))
            .frame(width: 50, height: 50)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
    }
}
