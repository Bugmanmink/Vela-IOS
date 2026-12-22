import Foundation
import Observation

/// What happened to each file in an import.
struct ImportReport: Equatable, Sendable, Identifiable {
    struct Failure: Equatable, Sendable, Identifiable {
        let id = UUID()
        let fileName: String
        let reason: String
    }

    let id = UUID()
    var addedCount = 0
    /// Files that gave an existing song its audio, for example after restoring a backup.
    var relinkedCount = 0
    var alreadyInLibraryCount = 0
    var failures: [Failure] = []

    var summary: String {
        var parts: [String] = []
        if addedCount > 0 { parts.append("\(addedCount) added") }
        if relinkedCount > 0 { parts.append("\(relinkedCount) matched to songs you already had") }
        if alreadyInLibraryCount > 0 { parts.append("\(alreadyInLibraryCount) already in your library") }
        if !failures.isEmpty { parts.append("\(failures.count) couldn't be imported") }
        return parts.isEmpty ? "Nothing to import." : parts.joined(separator: ", ") + "."
    }
}

/// Runs file imports one after another and merges the results into the library.
@MainActor
@Observable
final class ImportCoordinator {
    struct Progress: Equatable {
        var completed: Int
        var total: Int
        var currentFileName: String
    }

    private(set) var progress: Progress?
    private(set) var report: ImportReport?
    /// For binding to an alert. Closing the alert clears the report.
    var isReportPresented: Bool {
        get { report != nil }
        set { if !newValue { report = nil } }
    }

    private let library: LibraryStore
    private let importer: LocalFileImporter
    private let artworkStore: ArtworkStore
    @ObservationIgnored private var activeImport: Task<Void, Never>?

    init(library: LibraryStore, importer: LocalFileImporter, artworkStore: ArtworkStore) {
        self.library = library
        self.importer = importer
        self.artworkStore = artworkStore
    }

    var isImporting: Bool { progress != nil }

    /// Imports files, optionally adding them to a playlist. A second call waits for the first.
    func importFiles(_ urls: [URL], intoPlaylist playlistID: UUID? = nil) {
        guard !urls.isEmpty else { return }
        let previous = activeImport
        activeImport = Task {
            await previous?.value
            await run(urls, playlistID: playlistID)
        }
    }

    private func run(_ urls: [URL], playlistID: UUID?) async {
        guard library.state == .ready else { return }
        var report = ImportReport()
        var matcher = library.makeMatcher()
        var playlistTrackIDs: [UUID] = []

        for (index, url) in urls.enumerated() {
            progress = Progress(completed: index, total: urls.count, currentFileName: url.lastPathComponent)
            do {
                let trackID = try await importFile(url, matcher: &matcher, report: &report)
                playlistTrackIDs.append(trackID)
            } catch {
                report.failures.append(
                    ImportReport.Failure(fileName: url.lastPathComponent, reason: error.localizedDescription)
                )
            }
            removeTemporaryCopy(url)
        }

        if let playlistID, !playlistTrackIDs.isEmpty {
            do {
                try library.add(playlistTrackIDs, toPlaylist: playlistID)
            } catch {
                library.notice = error.localizedDescription
            }
        }
        await library.flush()
        progress = nil
        self.report = report
    }

    private func importFile(
        _ url: URL,
        matcher: inout TrackMatcher,
        report: inout ImportReport
    ) async throws -> UUID {
        let staged = try await importer.stage(url)
        let metadata = staged.metadata

        let matchedID = matcher.match(
            contentHash: staged.contentHash,
            title: metadata.title,
            artist: metadata.artist,
            duration: metadata.duration
        )
        // The match can be stale if the song was deleted while this file was being read.
        let existing = matchedID.flatMap(library.track)

        if let existing, library.hasPlayableFile(existing) {
            await importer.discard(staged)
            report.alreadyInLibraryCount += 1
            return existing.id
        }

        let artwork = await saveArtwork(metadata.artwork)
        let file = try await importer.commit(staged)

        if let existing {
            try library.attach(file, duration: metadata.duration, artwork: artwork, toTrack: existing.id)
            report.relinkedCount += 1
            return existing.id
        }

        let track = Track(
            title: metadata.title,
            artist: metadata.artist,
            albumTitle: metadata.albumTitle,
            duration: metadata.duration,
            isExplicit: metadata.isExplicit,
            artwork: artwork,
            origin: .localFile,
            localFile: file
        )
        library.insert(track)
        matcher.insert(track)
        report.addedCount += 1
        return track.id
    }

    /// A bad cover image shouldn't stop the song from being imported.
    private func saveArtwork(_ data: Data?) async -> ArtworkReference? {
        guard let data else { return nil }
        return try? await artworkStore.save(data)
    }

    /// The document picker and "Open in Vela" leave copies behind. Files anywhere else belong to
    /// the person and are never touched.
    private func removeTemporaryCopy(_ url: URL) {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        let temporary = URL.temporaryDirectory.standardizedFileURL.path(percentEncoded: false)
        let inbox = library.locations.root
            .appending(path: "Inbox", directoryHint: .isDirectory)
            .standardizedFileURL.path(percentEncoded: false)
        guard path.hasPrefix(temporary) || path.hasPrefix(inbox) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
