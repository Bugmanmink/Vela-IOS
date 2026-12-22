import Foundation

/// The whole library as it is written to disk.
struct LibraryDocument: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var savedAt: Date
    var tracks: [Track]
    var playlists: [Playlist]
    var settings: AppSettings

    init(
        savedAt: Date = Date(),
        tracks: [Track] = [],
        playlists: [Playlist] = [],
        settings: AppSettings = AppSettings()
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.savedAt = savedAt
        self.tracks = tracks
        self.playlists = playlists
        self.settings = settings
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .schemaVersion)
        guard version <= Self.currentSchemaVersion else {
            throw LibraryFileError.newerSchema(found: version, supported: Self.currentSchemaVersion)
        }
        schemaVersion = Self.currentSchemaVersion
        savedAt = try container.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
        tracks = try container.decodeIfPresent([Track].self, forKey: .tracks) ?? []
        playlists = try container.decodeIfPresent([Playlist].self, forKey: .playlists) ?? []
        settings = try container.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decoded(from data: Data) throws -> LibraryDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LibraryDocument.self, from: data)
    }
}

enum LibraryFileError: LocalizedError, Equatable {
    case newerSchema(found: Int, supported: Int)

    var errorDescription: String? {
        switch self {
        case .newerSchema(let found, let supported):
            "This library was saved by a newer version of Vela (format \(found); this version reads up to \(supported)). Update Vela to open it. Nothing has been changed."
        }
    }
}
