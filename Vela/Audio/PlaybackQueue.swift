import Foundation

enum RepeatMode: String, Codable, Sendable, CaseIterable {
    case off
    case all
    case one

    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// The play order. It is a plain value with no audio code in it, so every rule can be unit tested.
struct PlaybackQueue: Equatable, Sendable {
    /// Items have their own identity because the same track can be queued more than once.
    struct Item: Identifiable, Hashable, Sendable {
        let id: UUID
        let trackID: UUID
        /// Added by AutoPlay. In what's up next, these always come after songs the person chose.
        let isAutoPlay: Bool

        init(id: UUID = UUID(), trackID: UUID, isAutoPlay: Bool = false) {
            self.id = id
            self.trackID = trackID
            self.isAutoPlay = isAutoPlay
        }
    }

    enum AdvanceReason: Sendable {
        case trackEnded
        case userSkipped
    }

    enum Step: Equatable, Sendable {
        case play(Item)
        case restartCurrent
        case endOfQueue
    }

    private(set) var items: [Item] = []
    private(set) var currentIndex: Int?
    private(set) var isShuffled = false
    var repeatMode: RepeatMode = .off

    /// The order to return to when shuffle is turned off.
    private var unshuffledItems: [Item] = []

    var current: Item? {
        guard let currentIndex, items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    var upNext: [Item] {
        guard let currentIndex else { return [] }
        return Array(items.dropFirst(currentIndex + 1))
    }

    var isEmpty: Bool { items.isEmpty }

    /// True if a new song starts by itself when this one ends.
    var hasNextAfterCurrentEnds: Bool {
        var copy = self
        if case .play = copy.advance(.trackEnded) { return true }
        return false
    }

    // MARK: Building

    /// Replaces the queue. With shuffle on and no `startIndex`, playback starts at a random track.
    mutating func load(trackIDs: [UUID], startIndex: Int?, shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        load(trackIDs: trackIDs, startIndex: startIndex, shuffled: shuffled, using: &generator)
    }

    mutating func load(
        trackIDs: [UUID],
        startIndex: Int?,
        shuffled: Bool,
        using generator: inout some RandomNumberGenerator
    ) {
        items = trackIDs.map { Item(trackID: $0) }
        unshuffledItems = items
        isShuffled = false
        guard !items.isEmpty else {
            currentIndex = nil
            isShuffled = shuffled
            return
        }

        if let startIndex, items.indices.contains(startIndex) {
            currentIndex = startIndex
        } else {
            currentIndex = shuffled ? Int.random(in: items.indices, using: &generator) : 0
        }

        if shuffled {
            // Bring the chosen track to the front so nothing in the queue is skipped.
            if let current {
                items.removeAll { $0.id == current.id }
                items.shuffle(using: &generator)
                items.insert(current, at: 0)
                currentIndex = 0
            }
            isShuffled = true
        }
    }

    mutating func clear() {
        items = []
        unshuffledItems = []
        currentIndex = nil
    }

    // MARK: Moving through the queue

    mutating func advance(_ reason: AdvanceReason) -> Step {
        guard let currentIndex, !items.isEmpty else { return .endOfQueue }

        if reason == .trackEnded, repeatMode == .one {
            return .restartCurrent
        }

        let nextIndex = currentIndex + 1
        if items.indices.contains(nextIndex) {
            self.currentIndex = nextIndex
            return .play(items[nextIndex])
        }

        // Skipping past the end wraps under Repeat One as well, so the button is never dead.
        let wraps = repeatMode == .all || (repeatMode == .one && reason == .userSkipped)
        guard wraps else { return .endOfQueue }
        if items.count == 1 { return .restartCurrent }
        self.currentIndex = 0
        return .play(items[0])
    }

    mutating func goBack() -> Step {
        guard let currentIndex, !items.isEmpty else { return .endOfQueue }
        if currentIndex > 0 {
            self.currentIndex = currentIndex - 1
            return .play(items[currentIndex - 1])
        }
        guard repeatMode == .all, items.count > 1 else { return .restartCurrent }
        let lastIndex = items.count - 1
        self.currentIndex = lastIndex
        return .play(items[lastIndex])
    }

    mutating func jump(to itemID: Item.ID) -> Step {
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return .endOfQueue }
        currentIndex = index
        return .play(items[index])
    }

    // MARK: Shuffle

    mutating func setShuffled(_ shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffled(shuffled, using: &generator)
    }

    /// Turning shuffle on reorders only what is still to come. Turning it off restores the
    /// original order around the current track.
    mutating func setShuffled(_ shuffled: Bool, using generator: inout some RandomNumberGenerator) {
        guard shuffled != isShuffled else { return }
        isShuffled = shuffled
        guard let current, let currentIndex else { return }

        if shuffled {
            var chosen = upNext.filter { !$0.isAutoPlay }
            chosen.shuffle(using: &generator)
            items = Array(items.prefix(currentIndex + 1)) + chosen + upNext.filter(\.isAutoPlay)
        } else {
            items = unshuffledItems
            self.currentIndex = items.firstIndex { $0.id == current.id }
        }
    }

    // MARK: Editing

    mutating func insertNext(_ trackIDs: [UUID]) {
        let newItems = trackIDs.map { Item(trackID: $0) }
        guard !newItems.isEmpty else { return }
        guard let current, let currentIndex else {
            items = newItems
            unshuffledItems = newItems
            self.currentIndex = 0
            return
        }
        items.insert(contentsOf: newItems, at: currentIndex + 1)
        let originalIndex = unshuffledItems.firstIndex { $0.id == current.id } ?? (unshuffledItems.count - 1)
        unshuffledItems.insert(contentsOf: newItems, at: originalIndex + 1)
    }

    mutating func append(_ trackIDs: [UUID]) {
        let newItems = trackIDs.map { Item(trackID: $0) }
        guard !newItems.isEmpty else { return }
        Self.insertBeforeAutoPlay(newItems, in: &items, after: currentIndex)
        let currentID = current?.id
        let originalIndex = unshuffledItems.firstIndex { $0.id == currentID }
        Self.insertBeforeAutoPlay(newItems, in: &unshuffledItems, after: originalIndex)
        if currentIndex == nil { currentIndex = 0 }
    }

    private static func insertBeforeAutoPlay(_ newItems: [Item], in items: inout [Item], after index: Int?) {
        let start = index.map { $0 + 1 } ?? 0
        let position = items[start...].firstIndex(where: \.isAutoPlay) ?? items.count
        items.insert(contentsOf: newItems, at: position)
    }

    mutating func appendAutoPlay(_ trackIDs: [UUID]) {
        guard currentIndex != nil else { return }
        let newItems = trackIDs.map { Item(trackID: $0, isAutoPlay: true) }
        items.append(contentsOf: newItems)
        unshuffledItems.append(contentsOf: newItems)
    }

    /// Drops AutoPlay's songs that haven't started yet.
    mutating func removeUpcomingAutoPlay() {
        let upcoming = Set(upNext.filter(\.isAutoPlay).map(\.id))
        removeItems { upcoming.contains($0.id) }
    }

    /// Reorders the upcoming items. Offsets are relative to `upNext`.
    mutating func moveUpNext(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let currentIndex else { return }
        let upcoming = upNext.relocating(fromOffsets: source, toOffset: destination)
        items = Array(items.prefix(currentIndex + 1)) + upcoming
        if !isShuffled { unshuffledItems = items }
    }

    /// Removes upcoming items. Offsets are relative to `upNext`.
    mutating func removeUpNext(atOffsets offsets: IndexSet) {
        let upcoming = upNext
        let removed = Set(offsets.filter { upcoming.indices.contains($0) }.map { upcoming[$0].id })
        removeItems { removed.contains($0.id) }
    }

    /// Drops every queued copy of a track that has left the library. The current item stays,
    /// so the player decides what to do about it.
    mutating func removeUpcoming(trackIDs: Set<UUID>) {
        let currentID = current?.id
        removeItems { $0.id != currentID && trackIDs.contains($0.trackID) }
    }

    private mutating func removeItems(where shouldRemove: (Item) -> Bool) {
        let currentID = current?.id
        items.removeAll(where: shouldRemove)
        unshuffledItems.removeAll(where: shouldRemove)
        currentIndex = currentID.flatMap { id in items.firstIndex { $0.id == id } }
    }
}
