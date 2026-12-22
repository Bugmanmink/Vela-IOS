import Foundation
import Observation

enum LibraryError: LocalizedError, Equatable {
    case emptyPlaylistName
    case playlistNotFound
    case trackNotFound

    var errorDescription: String? {
        switch self {
        case .emptyPlaylistName: "Give the playlist a name."
        case .playlistNotFound: "That playlist no longer exists."
        case .trackNotFound: "That song is no longer in your library."
        }
    }
}

/// The library in memory. All changes go through here, and each one schedules a save.
@MainActor
@Observable
final class LibraryStore {
    enum State: Equatable {
        case loading
        case ready
        /// Loading failed. Saving is blocked so the file on disk can't be overwritten.
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var tracks: [Track] = []
    private(set) var playlists: [Playlist] = []
    private(set) var settings = AppSettings()

    /// Something the person should know about, such as a recovered library or a failed save.
    var notice: String?
    /// For binding to an alert. Closing the alert clears the notice.
    var isNoticePresented: Bool {
        get { notice != nil }
        set { if !newValue { notice = nil } }
    }

    let locations: LibraryLocations
    private let fileStore: LibraryFileStore
    @ObservationIgnored private var indexByID: [UUID: Int] = [:]
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var activeSave: Task<Void, Never>?
    @ObservationIgnored private var hasUnsavedChanges = false
    private let saveDelay: Duration

    init(locations: LibraryLocations, saveDelay: Duration = .milliseconds(400)) {
        self.locations = locations
        self.saveDelay = saveDelay
        self.fileStore = LibraryFileStore(locations: locations)
    }

    // MARK: Loading and saving

    func load() async {
        do {
            let result = try await fileStore.load()
            tracks = result.document.tracks
            let knownTrackIDs = Set(tracks.map(\.id))
            playlists = result.document.playlists.map { playlist in
                var playlist = playlist
                playlist.keepOnly(knownTrackIDs)
                return playlist
            }
            settings = result.document.settings
            rebuildIndex()
            notice = result.recoveryNotice
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Writes any unsaved changes now. Called when the app goes to the background.
    func flush() async {
        pendingSave?.cancel()
        pendingSave = nil
        // Only one save runs at a time, so an older copy can never land on top of a newer one.
        while let activeSave { await activeSave.value }
        guard state == .ready, hasUnsavedChanges else { return }
        hasUnsavedChanges = false

        let document = LibraryDocument(tracks: tracks, playlists: playlists, settings: settings)
        let save = Task {
            do {
                try await fileStore.save(document)
            } catch {
                hasUnsavedChanges = true
                notice = "Vela couldn't save your library: \(error.localizedDescription)"
            }
            activeSave = nil
        }
        activeSave = save
        await save.value
    }

    private func scheduleSave() {
        guard state == .ready else { return }
        hasUnsavedChanges = true
        pendingSave?.cancel()
        pendingSave = Task { [weak self, saveDelay] in
            do {
                try await Task.sleep(for: saveDelay)
            } catch {
                return // A newer change replaced this save.
            }
            await self?.flushFromTimer()
        }
    }

    private func flushFromTimer() async {
        // Clear the reference first so `flush` doesn't cancel the task it is running in.
        pendingSave = nil
        await flush()
    }

    private func rebuildIndex() {
        indexByID = Dictionary(
            tracks.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    // MARK: Tracks

    func track(_ id: UUID) -> Track? {
        guard let index = indexByID[id], tracks.indices.contains(index) else { return nil }
        return tracks[index]
    }

    func tracks(in playlist: Playlist) -> [Track] {
        playlist.trackIDs.compactMap(track)
    }

    func makeMatcher() -> TrackMatcher {
        TrackMatcher(tracks: tracks)
    }

    /// True when the track's file is recorded and is really on disk.
    func hasPlayableFile(_ track: Track) -> Bool {
        guard let file = track.localFile else { return false }
        return FileManager.default.fileExists(at: locations.audioFile(named: file.fileName))
    }

    func insert(_ track: Track) {
        guard indexByID[track.id] == nil else { return }
        tracks.append(track)
        indexByID[track.id] = tracks.count - 1
        scheduleSave()
    }

    /// Gives an existing track an audio file, keeping its playlists, favourite state and history.
    func attach(
        _ file: LocalAudioFile,
        duration: TimeInterval,
        artwork: ArtworkReference?,
        toTrack id: UUID
    ) throws {
        try updateTrack(id) { track in
            track.localFile = file
            if duration > 0 { track.duration = duration }
            if track.artwork == nil { track.artwork = artwork }
        }
    }

    func setFavorite(_ isFavorite: Bool, trackID: UUID) throws {
        try updateTrack(trackID) { $0.isFavorite = isFavorite }
    }

    func recordPlay(trackID: UUID, at date: Date = Date()) throws {
        try updateTrack(trackID) { track in
            track.playCount += 1
            track.lastPlayedAt = date
        }
    }

    /// Removes tracks from the library, every playlist and the disk.
    func deleteTracks(_ ids: Set<UUID>) throws {
        let deleted = tracks.filter { ids.contains($0.id) }
        guard !deleted.isEmpty else { return }

        tracks.removeAll { ids.contains($0.id) }
        rebuildIndex()
        for index in playlists.indices {
            playlists[index].remove(ids)
        }
        scheduleSave()

        for id in ids {
            // Most songs have no saved lyrics, so a missing file is normal.
            try? FileManager.default.removeItem(at: locations.lyricsFile(for: id))
        }

        let stillUsed = Set(tracks.compactMap(\.localFile?.fileName))
        for fileName in deleted.compactMap(\.localFile?.fileName) where !stillUsed.contains(fileName) {
            let url = locations.audioFile(named: fileName)
            if FileManager.default.fileExists(at: url) {
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    private func updateTrack(_ id: UUID, _ change: (inout Track) -> Void) throws {
        guard let index = indexByID[id], tracks.indices.contains(index) else {
            throw LibraryError.trackNotFound
        }
        change(&tracks[index])
        scheduleSave()
    }

    // MARK: Playlists

    func playlist(_ id: UUID) -> Playlist? {
        playlists.first { $0.id == id }
    }

    /// An assistant-built playlist passes `.aiCurated`, whose receipt can only be created for the
    /// `vela` vault space.
    @discardableResult
    func createPlaylist(
        name: String,
        emoji: String? = nil,
        artwork: ArtworkReference? = nil,
        origin: PlaylistOrigin = .user,
        trackIDs: [UUID] = []
    ) throws -> Playlist {
        let playlist = Playlist(
            name: try Self.validatedName(name),
            emoji: emoji,
            artwork: artwork,
            trackIDs: trackIDs.filter { indexByID[$0] != nil },
            origin: origin
        )
        playlists.append(playlist)
        scheduleSave()
        return playlist
    }

    func updatePlaylistDetails(
        _ id: UUID,
        name: String,
        emoji: String?,
        artwork: ArtworkReference?
    ) throws {
        let validName = try Self.validatedName(name)
        try updatePlaylist(id) { playlist in
            playlist.name = validName
            playlist.emoji = emoji
            playlist.artwork = artwork
            playlist.markUpdated()
        }
    }

    func setPlaylistFavorite(_ isFavorite: Bool, playlistID: UUID) throws {
        try updatePlaylist(playlistID) { $0.isFavorite = isFavorite }
    }

    func deletePlaylist(_ id: UUID) throws {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.playlistNotFound
        }
        playlists.remove(at: index)
        scheduleSave()
    }

    func movePlaylists(fromOffsets source: IndexSet, toOffset destination: Int) {
        playlists = playlists.relocating(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    /// Adds tracks and returns how many were new to the playlist.
    @discardableResult
    func add(_ trackIDs: [UUID], toPlaylist id: UUID) throws -> Int {
        let known = trackIDs.filter { indexByID[$0] != nil }
        var addedCount = 0
        try updatePlaylist(id) { addedCount = $0.append(known).count }
        return addedCount
    }

    func remove(_ trackIDs: Set<UUID>, fromPlaylist id: UUID) throws {
        try updatePlaylist(id) { $0.remove(trackIDs) }
    }

    func moveTracks(inPlaylist id: UUID, fromOffsets source: IndexSet, toOffset destination: Int) throws {
        try updatePlaylist(id) { $0.moveTracks(fromOffsets: source, toOffset: destination) }
    }

    private func updatePlaylist(_ id: UUID, _ change: (inout Playlist) -> Void) throws {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.playlistNotFound
        }
        change(&playlists[index])
        scheduleSave()
    }

    private static func validatedName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LibraryError.emptyPlaylistName }
        return trimmed
    }

    // MARK: Settings

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        var updated = settings
        change(&updated)
        guard updated != settings else { return }
        settings = updated
        scheduleSave()
    }
}
