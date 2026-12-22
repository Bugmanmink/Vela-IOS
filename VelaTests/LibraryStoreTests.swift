import Foundation
import Testing
@testable import Vela

/// A library in its own temporary folder.
private struct TemporaryLibrary {
    let locations: LibraryLocations

    init() throws {
        let base = FileManager.default.temporaryDirectory
            .appending(path: "VelaTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        locations = LibraryLocations(
            root: base.appending(path: "Documents", directoryHint: .isDirectory),
            staging: base.appending(path: "Staging", directoryHint: .isDirectory)
        )
        try locations.createDirectories()
    }

    func remove() {
        try? FileManager.default.removeItem(at: locations.root.deletingLastPathComponent())
    }

    /// Writes a small file and returns a track that points at it.
    func makeTrack(_ title: String, artist: String = "Artist") throws -> Track {
        let fileName = "\(title).flac"
        try Data(title.utf8).write(to: locations.audioFile(named: fileName))
        return Track(
            title: title,
            artist: artist,
            duration: 100,
            origin: .localFile,
            localFile: LocalAudioFile(
                fileName: fileName, byteCount: 1, contentHash: title,
                format: AudioFormatInfo(codec: .flac, sampleRate: 44_100, bitDepth: 16)
            )
        )
    }
}

@MainActor
struct LibraryStoreTests {
    private func openStore(_ temporary: TemporaryLibrary) async -> LibraryStore {
        let store = LibraryStore(locations: temporary.locations)
        await store.load()
        return store
    }

    @Test func everythingSurvivesARelaunch() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let store = await openStore(temporary)
        let first = try temporary.makeTrack("One")
        let second = try temporary.makeTrack("Two")
        store.insert(first)
        store.insert(second)
        let playlist = try store.createPlaylist(name: "  chill  ", emoji: "😴", trackIDs: [second.id, first.id])
        try store.setFavorite(true, trackID: first.id)
        store.updateSettings { $0.repeatMode = .all }
        await store.flush()

        let reopened = await openStore(temporary)
        #expect(reopened.state == .ready)
        #expect(reopened.notice == nil)
        #expect(reopened.track(first.id)?.isFavorite == true)
        #expect(reopened.playlist(playlist.id)?.name == "chill")
        #expect(reopened.playlist(playlist.id)?.emoji == "😴")
        #expect(reopened.playlist(playlist.id)?.trackIDs == [second.id, first.id])
        #expect(reopened.settings.repeatMode == .all)
    }

    @Test func changesSaveByThemselves() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let store = LibraryStore(locations: temporary.locations, saveDelay: .milliseconds(10))
        await store.load()
        try store.createPlaylist(name: "Autosaved")
        for _ in 0..<200 where !FileManager.default.fileExists(at: temporary.locations.libraryFile) {
            try await Task.sleep(for: .milliseconds(10))
        }
        let reopened = await openStore(temporary)
        #expect(reopened.playlists.map(\.name) == ["Autosaved"])
    }

    @Test func damagedFileFallsBackToThePreviousSaveAndIsKept() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let store = await openStore(temporary)
        try store.createPlaylist(name: "First")
        await store.flush()
        try store.createPlaylist(name: "Second")
        await store.flush()
        try Data("{ not json".utf8).write(to: temporary.locations.libraryFile)

        let reopened = await openStore(temporary)
        #expect(reopened.playlists.map(\.name) == ["First"])
        #expect(reopened.notice != nil)
        let files = try FileManager.default.contentsOfDirectory(
            atPath: temporary.locations.root.path(percentEncoded: false)
        )
        #expect(files.contains { $0.hasPrefix("Library.damaged-") })
    }

    @Test func aLibraryFromANewerVersionIsNeverOverwritten() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let newer = Data(#"{"schemaVersion": 99, "tracks": "unknown format"}"#.utf8)
        try newer.write(to: temporary.locations.libraryFile)

        let store = await openStore(temporary)
        guard case .failed = store.state else {
            Issue.record("Expected loading to fail, got \(store.state)")
            return
        }
        try store.createPlaylist(name: "Lost?")
        await store.flush()
        #expect(try Data(contentsOf: temporary.locations.libraryFile) == newer)
    }

    @Test func deletingATrackRemovesItEverywhere() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let store = await openStore(temporary)
        let kept = try temporary.makeTrack("Kept")
        let deleted = try temporary.makeTrack("Deleted")
        store.insert(kept)
        store.insert(deleted)
        let playlist = try store.createPlaylist(name: "Mix", trackIDs: [deleted.id, kept.id])

        try store.deleteTracks([deleted.id])
        #expect(store.track(deleted.id) == nil)
        #expect(store.track(kept.id) == kept)
        #expect(store.playlist(playlist.id)?.trackIDs == [kept.id])
        #expect(!FileManager.default.fileExists(at: temporary.locations.audioFile(named: "Deleted.flac")))
        #expect(store.hasPlayableFile(kept))
    }

    @Test func aPlaylistHoldsEachSongOnce() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let store = await openStore(temporary)
        let first = try temporary.makeTrack("One")
        let second = try temporary.makeTrack("Two")
        store.insert(first)
        store.insert(second)
        let playlist = try store.createPlaylist(name: "Mix", trackIDs: [first.id])
        #expect(try store.add([first.id, second.id, second.id, UUID()], toPlaylist: playlist.id) == 1)
        #expect(store.playlist(playlist.id)?.trackIDs == [first.id, second.id])
        try store.moveTracks(inPlaylist: playlist.id, fromOffsets: [1], toOffset: 0)
        #expect(store.playlist(playlist.id)?.trackIDs == [second.id, first.id])
    }

    @Test func playlistsNeedAName() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let store = await openStore(temporary)
        #expect(throws: LibraryError.emptyPlaylistName) { try store.createPlaylist(name: " \n ") }
    }

    @Test func attachingAFileKeepsTheTracksHistory() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let store = await openStore(temporary)
        let imported = Track(
            title: "Song", artist: "Artist", isFavorite: true,
            origin: TrackOrigin(source: .appleMusic, sourceTrackID: "7")
        )
        store.insert(imported)
        #expect(!store.hasPlayableFile(imported))

        let file = try #require(try temporary.makeTrack("Song").localFile)
        try store.attach(file, duration: 123, artwork: nil, toTrack: imported.id)
        let updated = try #require(store.track(imported.id))
        #expect(store.hasPlayableFile(updated))
        #expect(updated.isFavorite)
        #expect(updated.origin.source == .appleMusic)
        #expect(updated.duration == 123)
        #expect(updated.isLossless)
    }

    @Test func fileNamesCannotEscapeTheLibraryFolder() throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let url = temporary.locations.audioFile(named: "../../Library.json")
        #expect(url.deletingLastPathComponent().lastPathComponent == "Audio")
    }

    @Test func playlistsDropSongsTheLibraryNoLongerHas() async throws {
        let temporary = try TemporaryLibrary()
        defer { temporary.remove() }
        let kept = try temporary.makeTrack("Kept")
        let document = LibraryDocument(
            tracks: [kept], playlists: [Playlist(name: "Mix", trackIDs: [UUID(), kept.id])]
        )
        try document.encoded().write(to: temporary.locations.libraryFile)
        let store = await openStore(temporary)
        #expect(store.playlists.first?.trackIDs == [kept.id])
    }

    @Test func oldFilesWithMissingFieldsStillOpen() throws {
        let json = #"{"schemaVersion":1,"tracks":[{"id":"\#(UUID().uuidString)","title":"Old"}]}"#
        let document = try LibraryDocument.decoded(from: Data(json.utf8))
        #expect(document.tracks.first?.title == "Old")
        #expect(document.tracks.first?.artist == "")
        #expect(document.playlists.isEmpty)
    }
}
