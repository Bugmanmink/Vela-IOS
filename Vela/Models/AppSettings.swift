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
    /// Keeps playing songs from the library when the queue runs out.
    var isAutoPlayEnabled: Bool
    /// In seconds. 0 turns crossfade off.
    var crossfadeDuration: TimeInterval {
        didSet { crossfadeDuration = Self.validCrossfade(crossfadeDuration) }
    }

    static let crossfadeChoices: [TimeInterval] = [0, 2, 4, 6, 8, 10, 12]

    init(
        repeatMode: RepeatMode = .off,
        isShuffleEnabled: Bool = false,
        isAutoPlayEnabled: Bool = false,
        crossfadeDuration: TimeInterval = 0
    ) {
        self.repeatMode = repeatMode
        self.isShuffleEnabled = isShuffleEnabled
        self.isAutoPlayEnabled = isAutoPlayEnabled
        self.crossfadeDuration = Self.validCrossfade(crossfadeDuration)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        repeatMode = try container.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .off
        isShuffleEnabled = try container.decodeIfPresent(Bool.self, forKey: .isShuffleEnabled) ?? false
        isAutoPlayEnabled = try container.decodeIfPresent(Bool.self, forKey: .isAutoPlayEnabled) ?? false
        crossfadeDuration = Self.validCrossfade(
            try container.decodeIfPresent(TimeInterval.self, forKey: .crossfadeDuration) ?? 0
        )
    }

    private static func validCrossfade(_ seconds: TimeInterval) -> TimeInterval {
        seconds.isFinite ? min(max(seconds, 0), 12) : 0
    }
}
