import Foundation

/// Writes the playlist file format that most music apps can open.
enum M3UPlaylist {
    struct Entry: Equatable, Sendable {
        var fileName: String
        var title: String
        var artist: String
        var duration: TimeInterval
    }

    static func text(name: String, entries: [Entry]) -> String {
        var lines = ["#EXTM3U", "#PLAYLIST:\(singleLine(name))"]
        for entry in entries {
            let label = entry.artist.isEmpty ? entry.title : "\(entry.artist) - \(entry.title)"
            // -1 means the length isn't known.
            let seconds = entry.duration > 0 ? Int(entry.duration.rounded()) : -1
            lines.append("#EXTINF:\(seconds),\(singleLine(label))")
            lines.append(entry.fileName)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Numbered names keep the playlist's order when the folder is opened on a computer.
    static func fileName(position: Int, total: Int, title: String, artist: String, fileExtension: String) -> String {
        let digits = max(String(total).count, 2)
        let number = String(repeating: "0", count: max(digits - String(position).count, 0)) + String(position)
        let label = artist.isEmpty ? title : "\(artist) - \(title)"
        return "\(number) \(FileNameParser.safeStem(label)).\(fileExtension)"
    }

    private static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }
}
