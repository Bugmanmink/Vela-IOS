import SwiftUI

struct SongListView: View {
    @Environment(AppModel.self) private var model
    @State private var isPickingFiles = false
    @State private var pickedFiles: [URL] = []
    @State private var isShowingChecks = false

    private var songs: [Track] {
        model.library.tracks.sorted { $0.addedAt > $1.addedAt }
    }

    var body: some View {
        let songs = self.songs
        List {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, track in
                Button {
                    model.player.play(songs.map(\.id), startingAt: index)
                } label: {
                    SongRow(
                        track: track,
                        isCurrent: track.id == model.player.currentTrackID,
                        hasAudio: model.library.hasPlayableFile(track)
                    )
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        model.deleteTracks([track.id])
                    }
                }
                .swipeActions(edge: .leading) {
                    Button(
                        track.isFavorite ? "Unfavorite" : "Favorite",
                        systemImage: track.isFavorite ? "star.slash" : "star"
                    ) {
                        try? model.library.setFavorite(!track.isFavorite, trackID: track.id)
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
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if let progress = model.imports.progress {
                    ImportProgressView(progress: progress)
                }
                if model.player.currentTrack != nil {
                    PlayerBar()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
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
        .modifier(LibraryAlerts())
    }

    private func importPickedFiles() {
        model.imports.importFiles(pickedFiles)
        pickedFiles = []
    }
}

private struct SongRow: View {
    let track: Track
    let isCurrent: Bool
    let hasAudio: Bool

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(reference: track.artwork, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                    if track.isExplicit {
                        Image(systemName: "e.square.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Explicit")
                    }
                }
                Text(track.artist.isEmpty ? "Unknown Artist" : track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if track.isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Favorite")
            }
            if !hasAudio {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("No audio file")
            }
        }
        .contentShape(.rect)
        .opacity(hasAudio ? 1 : 0.5)
    }
}

private struct ImportProgressView: View {
    let progress: ImportCoordinator.Progress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Importing \(progress.completed + 1) of \(progress.total)")
                .font(.subheadline.weight(.semibold))
            ProgressView(value: Double(progress.completed), total: Double(progress.total))
            Text(progress.currentFileName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
    }
}

/// Import results, playback problems and library notices.
private struct LibraryAlerts: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var imports = model.imports
        @Bindable var player = model.player
        @Bindable var library = model.library

        content
            .alert(
                "Import finished", isPresented: $imports.isReportPresented, presenting: imports.report
            ) { _ in
                Button("OK") {}
            } message: { report in
                Text(message(for: report))
            }
            .alert(
                "Playback stopped", isPresented: $player.isErrorPresented, presenting: player.errorMessage
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(message)
            }
            .alert(
                "Library", isPresented: $library.isNoticePresented, presenting: library.notice
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(message)
            }
    }

    private func message(for report: ImportReport) -> String {
        let shown = report.failures.prefix(5).map { "\($0.fileName): \($0.reason)" }
        let hiddenCount = report.failures.count - shown.count
        let more = hiddenCount > 0 ? ["…and \(hiddenCount) more."] : []
        return ([report.summary] + shown + more).joined(separator: "\n\n")
    }
}
