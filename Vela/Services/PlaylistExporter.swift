import Foundation

enum PlaylistExportError: LocalizedError {
    case noFiles

    var errorDescription: String? {
        "None of the songs in this playlist have an audio file to export."
    }
}

/// Packs a playlist's own audio files and a playlist file into one zip.
actor PlaylistExporter {
    private let locations: LibraryLocations

    init(locations: LibraryLocations) {
        self.locations = locations
    }

    private var exportDirectory: URL {
        locations.staging.appending(path: "Export", directoryHint: .isDirectory)
    }

    /// Returns the zip. Songs without a file are left out.
    func makeArchive(name: String, tracks: [Track]) throws -> URL {
        let playable = tracks.compactMap { track -> (track: Track, source: URL)? in
            guard let file = track.localFile else { return nil }
            let source = locations.audioFile(named: file.fileName)
            return FileManager.default.fileExists(at: source) ? (track, source) : nil
        }
        guard !playable.isEmpty else { throw PlaylistExportError.noFiles }

        // Only the latest export is kept, so old ones don't fill up the phone.
        if FileManager.default.fileExists(at: exportDirectory) {
            try FileManager.default.removeItem(at: exportDirectory)
        }
        let folderName = FileNameParser.safeStem(name)
        let folder = exportDirectory.appending(path: folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var entries: [M3UPlaylist.Entry] = []
        for (index, item) in playable.enumerated() {
            let fileName = M3UPlaylist.fileName(
                position: index + 1,
                total: playable.count,
                title: item.track.title,
                artist: item.track.artist,
                fileExtension: item.source.pathExtension
            )
            let destination = folder.appending(path: fileName, directoryHint: .notDirectory)
            do {
                // A hard link takes no extra space.
                try FileManager.default.linkItem(at: item.source, to: destination)
            } catch {
                try FileManager.default.copyItem(at: item.source, to: destination)
            }
            entries.append(M3UPlaylist.Entry(
                fileName: fileName,
                title: item.track.title,
                artist: item.track.artist,
                duration: item.track.duration
            ))
        }
        try Data(M3UPlaylist.text(name: name, entries: entries).utf8)
            .write(to: folder.appending(path: "\(folderName).m3u8", directoryHint: .notDirectory))

        return try Self.zip(folder, to: exportDirectory.appending(path: "\(folderName).zip", directoryHint: .notDirectory))
    }

    /// Reading a folder "for uploading" makes iOS hand over a zip of it. That zip is deleted when
    /// the closure returns, so it has to be moved first.
    private static func zip(_ folder: URL, to destination: URL) throws -> URL {
        var coordinationError: NSError?
        var moveError: (any Error)?
        NSFileCoordinator().coordinate(
            readingItemAt: folder, options: .forUploading, error: &coordinationError
        ) { archive in
            do {
                try FileManager.default.moveItem(at: archive, to: destination)
            } catch {
                moveError = error
            }
        }
        if let error = coordinationError ?? moveError { throw error }
        return destination
    }
}
