import Foundation
import Observation
import UIKit

/// Creates Vela's services once and connects them to each other.
@MainActor
@Observable
final class AppModel {
    let library: LibraryStore
    let player: AudioPlayerManager
    let imports: ImportCoordinator
    let artworkStore: ArtworkStore
    let exporter: PlaylistExporter
    let lyrics: LyricsController

    @ObservationIgnored private var hasStarted = false
    /// Files opened from another app before the library had finished loading.
    @ObservationIgnored private var filesWaitingForLibrary: [URL] = []

    init(locations: LibraryLocations = .standard()) {
        let library = LibraryStore(locations: locations)
        let artworkStore = ArtworkStore(locations: locations)
        self.library = library
        self.artworkStore = artworkStore
        self.exporter = PlaylistExporter(locations: locations)
        self.lyrics = LyricsController(service: LyricsService(
            locations: locations,
            fetch: LyricsNetwork.fetch,
            readEmbedded: EmbeddedLyrics.read
        ))
        self.player = AudioPlayerManager(
            library: library,
            source: LocalFileSource(locations: locations),
            artworkStore: artworkStore
        )
        self.imports = ImportCoordinator(
            library: library,
            importer: LocalFileImporter(locations: locations),
            artworkStore: artworkStore
        )
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        // Leftover staging files only waste space, so failing to clear them is harmless.
        try? library.locations.clearStaging()
        await library.load()
        imports.importFiles(filesWaitingForLibrary)
        filesWaitingForLibrary = []
    }

    /// Handles "Open in Vela" and the share sheet.
    func openFile(_ url: URL) {
        guard url.isFileURL else { return }
        if library.state == .loading {
            filesWaitingForLibrary.append(url)
        } else {
            imports.importFiles([url])
        }
    }

    /// Runs a change to the library and shows a message if it can't be made.
    func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            library.notice = error.localizedDescription
        }
    }

    func deleteTracks(_ ids: Set<UUID>) {
        player.prepareToDelete(ids)
        do {
            try library.deleteTracks(ids)
        } catch {
            library.notice = "The song was removed, but its file couldn't be deleted: \(error.localizedDescription)"
        }
    }

    /// Asks iOS for a few extra seconds, so a save that has started can finish.
    func saveBeforeSuspension() {
        let application = UIApplication.shared
        let task = application.beginBackgroundTask(withName: "Save library")
        Task {
            await library.flush()
            application.endBackgroundTask(task)
        }
    }
}
