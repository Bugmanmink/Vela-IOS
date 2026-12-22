import Foundation

enum Lyrics: Equatable, Sendable {
    case synced(SyncedLyrics)
    case plain(String)
    case instrumental
}

/// Lyrics and where they came from, so an online source can be credited.
struct FoundLyrics: Equatable, Sendable {
    enum Source: Sendable {
        case audioFile
        case lrclib
    }

    var lyrics: Lyrics
    var source: Source
}

struct LyricWord: Hashable, Sendable {
    /// Includes the space after the word, so joining the words gives back the line.
    var text: String
    var start: TimeInterval
    var end: TimeInterval

    /// How much of the word has been sung, from 0 to 1.
    func progress(at time: TimeInterval) -> Double {
        guard end > start else { return time >= start ? 1 : 0 }
        return min(max((time - start) / (end - start), 0), 1)
    }
}

struct LyricLine: Identifiable, Hashable, Sendable {
    let id: Int
    var start: TimeInterval
    /// When the next line takes over.
    var end: TimeInterval
    /// Empty for a break with no singing.
    var words: [LyricWord]

    var text: String { words.map(\.text).joined().trimmingCharacters(in: .whitespaces) }
    var isBreak: Bool { words.isEmpty }
}

/// Lyrics with a time for every line, and for every word: real ones where the source has them, and
/// estimates where it doesn't.
struct SyncedLyrics: Hashable, Sendable {
    /// A line as a file or service gives it.
    struct Entry: Sendable {
        var start: TimeInterval
        var text: String
        /// Real word timings, if there are any.
        var words: [(text: String, start: TimeInterval)] = []
    }

    /// A gap shorter than this isn't worth showing as a break.
    static let shortestBreak: TimeInterval = 5

    let lines: [LyricLine]

    /// Returns `nil` if there are no words in the entries.
    init?(entries: [Entry]) {
        let sorted = entries
            .enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
        guard sorted.contains(where: { !Self.isBlank($0) }), let first = sorted.first else { return nil }

        var lines: [LyricLine] = []
        func append(start: TimeInterval, end: TimeInterval, words: [LyricWord]) {
            lines.append(LyricLine(id: lines.count, start: start, end: end, words: words))
        }

        if first.start >= Self.shortestBreak {
            append(start: 0, end: first.start, words: [])
        }
        for (index, entry) in sorted.enumerated() {
            let next = index + 1 < sorted.count ? sorted[index + 1].start : nil
            if Self.isBlank(entry) {
                // Many files end with an empty line, which only marks the end of the singing.
                guard let next, next - entry.start >= Self.shortestBreak else { continue }
                append(start: entry.start, end: next, words: [])
            } else {
                let words = Self.timedWords(for: entry, nextStart: next)
                append(start: entry.start, end: next ?? words.last?.end ?? entry.start, words: words)
            }
        }
        self.lines = lines
    }

    /// The line being sung, or `nil` before the first one.
    func lineIndex(at time: TimeInterval) -> Int? {
        var low = 0
        var high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    private static func isBlank(_ entry: Entry) -> Bool {
        entry.text.allSatisfy { $0.isWhitespace || $0 == "♪" }
    }

    private static func timedWords(for entry: Entry, nextStart: TimeInterval?) -> [LyricWord] {
        if !entry.words.isEmpty {
            return entry.words.enumerated().map { index, word in
                let isLast = index == entry.words.count - 1
                let naturalEnd = word.start + estimatedDuration(of: word.text)
                let limit = isLast ? nextStart : entry.words[index + 1].start
                return LyricWord(
                    text: word.text, start: word.start, end: max(min(naturalEnd, limit ?? naturalEnd), word.start)
                )
            }
        }

        // No word timings, so share the line's time out by the length of each word.
        let texts = splitKeepingSpaces(entry.text)
        let durations = texts.map(estimatedDuration)
        let natural = durations.reduce(0, +)
        let available = nextStart.map { max($0 - entry.start, 0) } ?? natural
        // A line that is sung slowly gets stretched a little, but a long gap after it doesn't count.
        let total = min(natural * 1.6, available)
        var time = entry.start
        return zip(texts, durations).map { text, duration in
            let end = time + duration / natural * total
            defer { time = end }
            return LyricWord(text: text, start: time, end: end)
        }
    }

    /// Roughly how long a word takes to sing.
    private static func estimatedDuration(of text: String) -> TimeInterval {
        let letters = text.count { $0.isLetter || $0.isNumber }
        return 0.12 + 0.05 * Double(max(letters, 1))
    }

    private static func splitKeepingSpaces(_ text: String) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.enumerated().map { index, word in
            index == words.count - 1 ? String(word) : "\(word) "
        }
    }
}
