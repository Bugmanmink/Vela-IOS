import CryptoKit
import Foundation
import UniformTypeIdentifiers

enum LocalImportError: LocalizedError, Equatable {
    case unsupportedType(String)
    case emptyFile

    var errorDescription: String? {
        switch self {
        case .unsupportedType(let fileExtension):
            fileExtension.isEmpty
                ? "This file has no extension, so Vela can't tell what it is."
                : "Vela can't import .\(fileExtension) files."
        case .emptyFile:
            "This file is empty."
        }
    }
}

/// A file that has been copied in and read, but is not part of the library yet.
struct StagedAudioFile: Sendable {
    let stagedURL: URL
    let fileExtension: String
    let byteCount: Int64
    let contentHash: String
    let metadata: AudioMetadata
}

/// Copies audio files into Vela. Files pass through a staging folder, so a failed or interrupted
/// import never leaves a half-written file in the library.
actor LocalFileImporter {
    static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "aac", "alac", "wav", "wave", "aif", "aiff", "flac", "caf",
    ]

    /// What the document picker lets people choose.
    static var pickerTypes: [UTType] {
        let flac = UTType(filenameExtension: "flac", conformingTo: .audio)
        let caf = UTType(filenameExtension: "caf", conformingTo: .audio)
        return [.mp3, .mpeg4Audio, .wav, .aiff] + [flac, caf].compactMap { $0 }
    }

    private let locations: LibraryLocations

    init(locations: LibraryLocations) {
        self.locations = locations
    }

    func stage(_ sourceURL: URL) async throws -> StagedAudioFile {
        let fileExtension = sourceURL.pathExtension.lowercased()
        guard Self.supportedExtensions.contains(fileExtension) else {
            throw LocalImportError.unsupportedType(fileExtension)
        }

        try locations.createDirectories()
        let stagedURL = locations.staging.appending(
            path: "\(UUID().uuidString).\(fileExtension)", directoryHint: .notDirectory
        )
        try Self.copy(from: sourceURL, to: stagedURL)

        do {
            let (hash, byteCount) = try Self.hash(of: stagedURL)
            guard byteCount > 0 else { throw LocalImportError.emptyFile }
            let metadata = try await AudioMetadataReader.read(
                url: stagedURL, originalFileName: sourceURL.lastPathComponent
            )
            return StagedAudioFile(
                stagedURL: stagedURL,
                fileExtension: fileExtension,
                byteCount: byteCount,
                contentHash: hash,
                metadata: metadata
            )
        } catch {
            try? FileManager.default.removeItem(at: stagedURL)
            throw error
        }
    }

    /// Moves a staged file into the library folder.
    func commit(_ staged: StagedAudioFile) throws -> LocalAudioFile {
        let fileName = FileNameParser.storedFileName(
            title: staged.metadata.title,
            artist: staged.metadata.artist,
            contentHash: staged.contentHash,
            fileExtension: staged.fileExtension
        )
        let destination = locations.audioFile(named: fileName)
        if FileManager.default.fileExists(at: destination) {
            // The name includes the content hash, so this is the same file from an earlier install.
            try FileManager.default.removeItem(at: staged.stagedURL)
        } else {
            try FileManager.default.moveItem(at: staged.stagedURL, to: destination)
        }
        return LocalAudioFile(
            fileName: fileName,
            byteCount: staged.byteCount,
            contentHash: staged.contentHash,
            format: staged.metadata.format
        )
    }

    func discard(_ staged: StagedAudioFile) {
        try? FileManager.default.removeItem(at: staged.stagedURL)
    }

    /// Files handed over by iOS are either temporary copies or need permission to read. The
    /// coordinator also downloads iCloud Drive files that aren't on the device yet.
    private static func copy(from source: URL, to destination: URL) throws {
        let hasScopedAccess = source.startAccessingSecurityScopedResource()
        defer { if hasScopedAccess { source.stopAccessingSecurityScopedResource() } }

        var coordinationError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator().coordinate(
            readingItemAt: source, options: .withoutChanges, error: &coordinationError
        ) { readableURL in
            do {
                try FileManager.default.copyItem(at: readableURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError { throw error }
    }

    /// Hashes in 1 MB pieces so a large WAV never has to fit in memory.
    private static func hash(of url: URL) throws -> (hash: String, byteCount: Int64) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var byteCount: Int64 = 0
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
            byteCount += Int64(chunk.count)
        }
        return (hasher.finalize().map { String(format: "%02x", $0) }.joined(), byteCount)
    }
}
