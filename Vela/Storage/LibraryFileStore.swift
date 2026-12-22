import Foundation

/// Reads and writes `Library.json`. Being an actor keeps saves in order and off the main thread.
actor LibraryFileStore {
    struct LoadResult: Sendable {
        var document: LibraryDocument
        /// Set when the main file could not be read and something else was used in its place.
        var recoveryNotice: String?
    }

    private let locations: LibraryLocations

    init(locations: LibraryLocations) {
        self.locations = locations
    }

    /// Loads the library, falling back to the previous save if the main file is damaged.
    /// A damaged file is renamed and kept, never deleted.
    func load() throws -> LoadResult {
        try locations.createDirectories()

        guard FileManager.default.fileExists(at: locations.libraryFile) else {
            if let previous = try? read(locations.previousLibraryFile) {
                return LoadResult(document: previous, recoveryNotice: "Vela restored your last saved library.")
            }
            return LoadResult(document: LibraryDocument(), recoveryNotice: nil)
        }

        do {
            return LoadResult(document: try read(locations.libraryFile), recoveryNotice: nil)
        } catch let error as LibraryFileError {
            // Written by a newer version of the app. The file is fine, so leave it alone.
            throw error
        } catch {
            let damagedName = "Library.damaged-\(Int(Date().timeIntervalSince1970)).json"
            let damagedFile = locations.root.appending(path: damagedName, directoryHint: .notDirectory)
            try FileManager.default.moveItem(at: locations.libraryFile, to: damagedFile)

            if let previous = try? read(locations.previousLibraryFile) {
                return LoadResult(
                    document: previous,
                    recoveryNotice: "Your library file was damaged, so Vela opened the previous save. The damaged file was kept as \(damagedName)."
                )
            }
            return LoadResult(
                document: LibraryDocument(),
                recoveryNotice: "Your library file could not be read. It was kept as \(damagedName) and Vela started a new library."
            )
        }
    }

    /// Writes atomically, so a crash or a full disk leaves the last good file in place.
    func save(_ document: LibraryDocument) throws {
        try locations.createDirectories()
        let data = try document.encoded()
        if FileManager.default.fileExists(at: locations.libraryFile) {
            let current = try Data(contentsOf: locations.libraryFile)
            try current.write(to: locations.previousLibraryFile, options: .atomic)
        }
        try data.write(to: locations.libraryFile, options: .atomic)
    }

    private func read(_ url: URL) throws -> LibraryDocument {
        try LibraryDocument.decoded(from: Data(contentsOf: url))
    }
}
