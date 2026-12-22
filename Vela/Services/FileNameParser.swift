import Foundation

/// Works out a title and artist from a file name when the file has no tags, and builds readable
/// names for the files Vela stores.
enum FileNameParser {
    struct Result: Equatable, Sendable {
        var title: String
        var artist: String?
    }

    /// "03 - Artist - Title.mp3", "Artist - Title.mp3" and "03. Title.mp3" are all understood.
    static func parse(fileName: String) -> Result {
        let stem = (fileName as NSString).deletingPathExtension
            .replacing("_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var parts = stem
            .components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // A leading track number is either its own part ("03 - …") or a prefix ("03. …").
        if parts.count > 1, parts[0].wholeMatch(of: /\d{1,3}\.?/) != nil {
            parts.removeFirst()
        } else if let first = parts.first {
            let withoutNumber = first.replacing(/^\d{1,3}(?:\.|\))\s+|^0\d\s+/, with: "")
            if !withoutNumber.isEmpty { parts[0] = withoutNumber }
        }

        guard let first = parts.first else {
            return Result(title: stem.isEmpty ? "Untitled" : stem, artist: nil)
        }
        guard parts.count > 1 else {
            return Result(title: first, artist: nil)
        }
        return Result(title: parts.dropFirst().joined(separator: " - "), artist: first)
    }

    /// A name that is readable in the Files app and unique to the file's contents.
    static func storedFileName(title: String, artist: String, contentHash: String, fileExtension: String) -> String {
        let label = artist.isEmpty ? title : "\(artist) - \(title)"
        return "\(safeStem(label)) [\(contentHash.prefix(8))].\(fileExtension.lowercased())"
    }

    /// Removes what a file name can't hold on iOS, macOS or Windows, and keeps it to a safe length.
    static func safeStem(_ label: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let safe = label
            .components(separatedBy: forbidden)
            .joined(separator: " ")
            .split(separator: " ")
            .joined(separator: " ")
        // iOS limits a name to 255 bytes, and one emoji can take more than 20.
        var shortened = ""
        for character in safe {
            guard shortened.utf8.count + String(character).utf8.count <= 160 else { break }
            shortened.append(character)
        }
        while shortened.hasPrefix(".") { shortened.removeFirst() }
        let stem = shortened.trimmingCharacters(in: .whitespaces)
        return stem.isEmpty ? "Audio" : stem
    }
}
