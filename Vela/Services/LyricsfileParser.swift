import Foundation

/// Reads the timed lines of a Lyricsfile, the YAML format LRCLIB uses for word timings.
///
/// This isn't a YAML parser. It understands the plain layout those files use and returns `nil`
/// for anything else, and Vela then uses the ordinary synced lyrics that come with every record.
enum LyricsfileParser {
    static func parse(_ text: String) -> SyncedLyrics? {
        var entries: [SyncedLyrics.Entry] = []
        var line = PartialLine()
        var lineIndent: Int?
        var wordIndent: Int?
        var isInLines = false

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let content = rawLine.drop { $0 == " " }
            if content.isEmpty || content.hasPrefix("#") { continue }
            var indent = rawLine.count - content.count

            if !isInLines {
                isInLines = indent == 0 && content.trimmingCharacters(in: .whitespaces) == "lines:"
                continue
            }
            // Another top-level section, such as "plain:", ends the timed lines.
            if indent == 0, !content.hasPrefix("-") { break }

            var field = content
            if content.hasPrefix("- ") {
                if lineIndent == nil || indent == lineIndent {
                    lineIndent = indent
                    wordIndent = nil
                    guard line.finish(into: &entries) else { return nil }
                    line = PartialLine(hasStarted: true)
                } else if indent == wordIndent || (wordIndent == nil && line.isReadingWords) {
                    wordIndent = indent
                    line.words.append(PartialWord())
                } else {
                    return nil
                }
                field = content.dropFirst(2).drop { $0 == " " }
                indent += content.count - field.count
            }

            guard let (key, value) = keyAndValue(in: field) else { return nil }
            let isWordField = wordIndent.map { indent > $0 } ?? false
            switch key {
            case "words":
                guard !isWordField, value.isEmpty || value == "[]" else { return nil }
                line.isReadingWords = value.isEmpty
            case "text":
                guard let string = string(from: value) else { return nil }
                if isWordField { line.words[line.words.count - 1].text = string } else { line.text = string }
            case "start_ms":
                guard let milliseconds = Double(value) else { return nil }
                if isWordField {
                    line.words[line.words.count - 1].start = milliseconds / 1000
                } else {
                    line.start = milliseconds / 1000
                }
            default:
                break // "end_ms" and fields added in later versions aren't needed.
            }
        }

        guard line.finish(into: &entries) else { return nil }
        return SyncedLyrics(entries: entries)
    }

    private struct PartialWord {
        var text: String?
        var start: TimeInterval?
    }

    private struct PartialLine {
        var hasStarted = false
        var text: String?
        var start: TimeInterval?
        var words: [PartialWord] = []
        var isReadingWords = false

        /// Returns `false` if something that has to be there is missing.
        func finish(into entries: inout [SyncedLyrics.Entry]) -> Bool {
            guard hasStarted else { return true }
            guard let text, let start else { return false }
            var timed: [(text: String, start: TimeInterval)] = []
            for word in words {
                guard let text = word.text, let start = word.start else { return false }
                timed.append((text, start))
            }
            entries.append(SyncedLyrics.Entry(start: start, text: text, words: timed))
            return true
        }
    }

    private static func keyAndValue(in field: Substring) -> (key: String, value: String)? {
        guard let colon = field.firstIndex(of: ":") else { return nil }
        let key = field[..<colon]
        guard key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }
        let value = field[field.index(after: colon)...]
        guard value.isEmpty || value.first == " " else { return nil }
        return (String(key), value.trimmingCharacters(in: .whitespaces))
    }

    /// Handles 'single', "double" and plain strings.
    private static func string(from value: String) -> String? {
        guard let first = value.first else { return "" }
        if first == "'" {
            guard value.count >= 2, value.last == "'" else { return nil }
            return String(value.dropFirst().dropLast()).replacing("''", with: "'")
        }
        if first == "\"" {
            // These follow the same rules as JSON strings in every case that turns up here.
            return try? JSONDecoder().decode(String.self, from: Data(value.utf8))
        }
        // Characters that start YAML syntax this reader doesn't handle, such as "|" for a block.
        guard !"|>&*!%@`[]{}#".contains(first) else { return nil }
        return value
    }
}
