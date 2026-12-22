import Foundation

enum PlaylistSummary {
    /// For example "12 songs · 43 min" or "1 song".
    static func text(songCount: Int, duration: TimeInterval) -> String {
        guard songCount > 0 else { return "No songs" }
        let songs = songCount == 1 ? "1 song" : "\(songCount) songs"
        guard duration.isFinite, duration > 0 else { return songs }

        let minutes = max(Int((duration / 60).rounded()), 1)
        guard minutes >= 60 else { return "\(songs) · \(minutes) min" }
        let (hours, remainder) = (minutes / 60, minutes % 60)
        return remainder == 0 ? "\(songs) · \(hours) hr" : "\(songs) · \(hours) hr \(remainder) min"
    }
}

enum EmojiInput {
    /// The last emoji in the text, so typing a second one replaces the first.
    static func lastEmoji(in text: String) -> String? {
        text.last(where: isEmoji).map(String.init)
    }

    private static func isEmoji(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first else { return false }
        // Digits and symbols such as "#" count as emoji only when a second scalar makes them one.
        return first.properties.isEmojiPresentation
            || (first.properties.isEmoji && character.unicodeScalars.count > 1)
    }
}
