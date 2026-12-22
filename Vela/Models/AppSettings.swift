import Foundation

/// The app icons bundled in the asset catalog.
enum AppIconChoice: String, Codable, Sendable, CaseIterable, Identifiable {
    case standard
    case winter
    case blue

    var id: String { rawValue }

    /// The name iOS expects. `nil` selects the primary icon.
    var alternateIconName: String? {
        switch self {
        case .standard: nil
        case .winter: "AppIcon-Winter"
        case .blue: "AppIcon-Blue"
        }
    }

    var displayName: String {
        switch self {
        case .standard: "Vela"
        case .winter: "Winter"
        case .blue: "Blue"
        }
    }

    init(alternateIconName: String?) {
        self = Self.allCases.first { $0.alternateIconName == alternateIconName } ?? .standard
    }
}

/// Settings that are saved with the library.
///
/// Server passwords and tokens must never be added here. This struct is written to a readable
/// JSON file and included in backups.
struct AppSettings: Codable, Hashable, Sendable {
    var repeatMode: RepeatMode
    var isShuffleEnabled: Bool

    init(repeatMode: RepeatMode = .off, isShuffleEnabled: Bool = false) {
        self.repeatMode = repeatMode
        self.isShuffleEnabled = isShuffleEnabled
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        repeatMode = try container.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .off
        isShuffleEnabled = try container.decodeIfPresent(Bool.self, forKey: .isShuffleEnabled) ?? false
    }
}
