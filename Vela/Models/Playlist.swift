import Foundation

/// The public page a playlist was imported from, kept so it can be re-synced later.
struct ImportedPlaylistSource: Codable, Hashable, Sendable {
    var source: TrackSource
    var url: URL
    var lastSyncedAt: Date
}

/// How a playlist came to exist.
enum PlaylistOrigin: Codable, Hashable, Sendable {
    case user
    case imported(ImportedPlaylistSource)
    /// Built by an assistant. It cannot exist without a receipt; see `ProvenanceReceipt`.
    case aiCurated(ProvenanceReceipt)

    private enum Kind: String, Codable {
        case user
        case imported
        case aiCurated
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case imported
        case receipt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .user:
            self = .user
        case .imported:
            self = .imported(try container.decode(ImportedPlaylistSource.self, forKey: .imported))
        case .aiCurated:
            self = .aiCurated(try container.decode(ProvenanceReceipt.self, forKey: .receipt))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .user:
            try container.encode(Kind.user, forKey: .kind)
        case .imported(let source):
            try container.encode(Kind.imported, forKey: .kind)
            try container.encode(source, forKey: .imported)
        case .aiCurated(let receipt):
            try container.encode(Kind.aiCurated, forKey: .kind)
            try container.encode(receipt, forKey: .receipt)
        }
    }
}

struct Playlist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var emoji: String?
    var artwork: ArtworkReference?
    var isFavorite: Bool
    /// Ordered, and each track appears at most once.
    private(set) var trackIDs: [UUID]
    var origin: PlaylistOrigin
    let createdAt: Date
    private(set) var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        emoji: String? = nil,
        artwork: ArtworkReference? = nil,
        isFavorite: Bool = false,
        trackIDs: [UUID] = [],
        origin: PlaylistOrigin = .user,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.artwork = artwork
        self.isFavorite = isFavorite
        self.trackIDs = trackIDs.removingDuplicates()
        self.origin = origin
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        emoji = try container.decodeIfPresent(String.self, forKey: .emoji)
        artwork = try container.decodeIfPresent(ArtworkReference.self, forKey: .artwork)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        trackIDs = (try container.decodeIfPresent([UUID].self, forKey: .trackIDs) ?? []).removingDuplicates()
        origin = try container.decodeIfPresent(PlaylistOrigin.self, forKey: .origin) ?? .user
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    /// Appends the tracks that are not already here and returns the ones it added.
    @discardableResult
    mutating func append(_ newTrackIDs: [UUID], at date: Date = Date()) -> [UUID] {
        var known = Set(trackIDs)
        let added = newTrackIDs.filter { known.insert($0).inserted }
        guard !added.isEmpty else { return [] }
        trackIDs.append(contentsOf: added)
        updatedAt = date
        return added
    }

    mutating func remove(_ removedTrackIDs: Set<UUID>, at date: Date = Date()) {
        let remaining = trackIDs.filter { !removedTrackIDs.contains($0) }
        guard remaining.count != trackIDs.count else { return }
        trackIDs = remaining
        updatedAt = date
    }

    /// Drops songs that aren't in the library. This is a repair, so it doesn't count as an update.
    mutating func keepOnly(_ knownTrackIDs: Set<UUID>) {
        trackIDs.removeAll { !knownTrackIDs.contains($0) }
    }

    /// Uses the same offset meaning as SwiftUI's `onMove`.
    mutating func moveTracks(fromOffsets source: IndexSet, toOffset destination: Int, at date: Date = Date()) {
        let reordered = trackIDs.relocating(fromOffsets: source, toOffset: destination)
        guard reordered != trackIDs else { return }
        trackIDs = reordered
        updatedAt = date
    }

    mutating func markUpdated(at date: Date = Date()) {
        updatedAt = date
    }
}

extension Array {
    /// Moves the elements at `source` so they sit before the element currently at `destination`.
    func relocating(fromOffsets source: IndexSet, toOffset destination: Int) -> [Element] {
        let valid = source.filter { indices.contains($0) }
        guard !valid.isEmpty else { return self }
        let moving = valid.map { self[$0] }
        let clamped = Swift.min(Swift.max(destination, 0), count)
        let insertionIndex = clamped - valid.filter { $0 < clamped }.count
        let removed = Set(valid)
        var result = enumerated().filter { !removed.contains($0.offset) }.map(\.element)
        result.insert(contentsOf: moving, at: insertionIndex)
        return result
    }
}

extension Array where Element: Hashable {
    func removingDuplicates() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
