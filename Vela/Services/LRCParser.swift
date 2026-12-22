import Foundation

/// Reads LRC, the usual text format for synced lyrics:
///
///     [offset:+250]
///     [00:12.34]First line
///     [01:02.50][02:10.00]A line that is sung twice
///     [00:15.00]<00:15.00>With <00:15.40>word <00:15.90>times
enum LRCParser {
    /// Returns `nil` if the text has no timed lines, which means it is ordinary lyrics.
    static func parse(_ text: String) -> SyncedLyrics? {
        var entries: [SyncedLyrics.Entry] = []
        var offset: TimeInterval = 0

        for rawLine in text.split(whereSeparator: \.isNewline) {
            var rest = rawLine.drop(while: \.isWhitespace)
            var starts: [TimeInterval] = []
            while let (tag, remainder) = leadingTag(in: rest, open: "[", close: "]") {
                if let time = seconds(from: tag) {
                    starts.append(time)
                } else if starts.isEmpty, tag.lowercased().hasPrefix("offset:") {
                    // A positive offset means the lyrics should appear earlier.
                    let value = tag.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces)
                    offset = (Double(value) ?? 0) / 1000
                } else {
                    break
                }
                rest = remainder.drop(while: \.isWhitespace)
            }
            guard !starts.isEmpty else { continue }

            let words = timedWords(in: rest)
            let line = words.isEmpty ? String(rest) : words.map(\.text).joined()
            for start in starts {
                // Word times are absolute, so they only fit a line that is sung once.
                entries.append(SyncedLyrics.Entry(
                    start: start,
                    text: line.trimmingCharacters(in: .whitespaces),
                    words: starts.count == 1 ? words : []
                ))
            }
        }

        let shifted = entries.map { entry in
            SyncedLyrics.Entry(
                start: max(entry.start - offset, 0),
                text: entry.text,
                words: entry.words.map { ($0.text, max($0.start - offset, 0)) }
            )
        }
        return SyncedLyrics(entries: shifted)
    }

    /// Splits "<00:15.00>With <00:15.40>word" into words and times. Empty if there are none.
    private static func timedWords(in text: Substring) -> [(text: String, start: TimeInterval)] {
        guard text.hasPrefix("<") else { return [] }
        var words: [(text: String, start: TimeInterval)] = []
        var rest = text
        while let (tag, remainder) = leadingTag(in: rest, open: "<", close: ">"), let time = seconds(from: tag) {
            let end = remainder.firstIndex(of: "<") ?? remainder.endIndex
            let word = remainder[..<end]
            // A time with nothing after it only marks where the last word ends.
            if !word.allSatisfy(\.isWhitespace) { words.append((String(word), time)) }
            rest = remainder[end...]
        }
        return rest.isEmpty ? words : []
    }

    private static func leadingTag(
        in text: Substring, open: Character, close: Character
    ) -> (tag: Substring, remainder: Substring)? {
        guard text.first == open, let end = text.firstIndex(of: close) else { return nil }
        return (text[text.index(after: text.startIndex)..<end], text[text.index(after: end)...])
    }

    /// "01:02.50", "1:02:500" and "01:02" are all in use.
    private static func seconds(from tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let minutes = Int(parts[0]), minutes >= 0
        else { return nil }
        let secondsText = parts.count == 3 ? "\(parts[1]).\(parts[2])" : String(parts[1])
        guard secondsText.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              let seconds = Double(secondsText)
        else { return nil }
        return Double(minutes) * 60 + seconds
    }
}
