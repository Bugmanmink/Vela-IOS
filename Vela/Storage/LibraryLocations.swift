import Foundation

/// Every path Vela writes to.
///
/// The library lives in Documents, which is shared with the Files app. That way the JSON, audio
/// and artwork can be copied out by hand if a signing certificate is revoked.
struct LibraryLocations: Sendable {
    let root: URL
    let staging: URL

    init(root: URL, staging: URL) {
        self.root = root
        self.staging = staging
    }

    static func standard() -> LibraryLocations {
        LibraryLocations(
            root: URL.documentsDirectory,
            staging: URL.temporaryDirectory.appending(path: "VelaImport", directoryHint: .isDirectory)
        )
    }

    var libraryFile: URL { root.appending(path: "Library.json", directoryHint: .notDirectory) }
    var previousLibraryFile: URL { root.appending(path: "Library.previous.json", directoryHint: .notDirectory) }
    var audioDirectory: URL { root.appending(path: "Audio", directoryHint: .isDirectory) }
    var artworkDirectory: URL { root.appending(path: "Artwork", directoryHint: .isDirectory) }

    var lyricsDirectory: URL { root.appending(path: "Lyrics", directoryHint: .isDirectory) }

    func lyricsFile(for trackID: UUID) -> URL {
        lyricsDirectory.appending(path: "\(trackID.uuidString).json", directoryHint: .notDirectory)
    }

    func audioFile(named fileName: String) -> URL {
        audioDirectory.appending(path: Self.lastComponent(of: fileName), directoryHint: .notDirectory)
    }

    func artworkFile(named fileName: String) -> URL {
        artworkDirectory.appending(path: Self.lastComponent(of: fileName), directoryHint: .notDirectory)
    }

    func createDirectories() throws {
        for directory in [root, audioDirectory, artworkDirectory, staging] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    /// Removes files left behind by an import that was interrupted.
    func clearStaging() throws {
        if FileManager.default.fileExists(atPath: staging.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: staging)
        }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    }

    /// File names come from JSON that a person may have edited, so a name such as "../x" must
    /// not be able to point outside Vela's folders.
    private static func lastComponent(of fileName: String) -> String {
        fileName.split(separator: "/").last.map(String.init) ?? "_"
    }
}

extension FileManager {
    func fileExists(at url: URL) -> Bool {
        fileExists(atPath: url.path(percentEncoded: false))
    }
}
