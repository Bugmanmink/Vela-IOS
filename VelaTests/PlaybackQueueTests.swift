import Foundation
import Testing
@testable import Vela

struct PlaybackQueueTests {
    private let ids = (0..<5).map { _ in UUID() }

    private func queue(startIndex: Int? = 0, shuffled: Bool = false, repeatMode: RepeatMode = .off) -> PlaybackQueue {
        var queue = PlaybackQueue()
        queue.load(trackIDs: ids, startIndex: startIndex, shuffled: shuffled)
        queue.repeatMode = repeatMode
        return queue
    }

    private func trackID(_ step: PlaybackQueue.Step) -> UUID? {
        if case .play(let item) = step { item.trackID } else { nil }
    }

    @Test func playsInOrderThenStops() {
        var queue = queue()
        #expect(ids.dropFirst().allSatisfy { trackID(queue.advance(.trackEnded)) == $0 })
        #expect(queue.advance(.trackEnded) == .endOfQueue)
        #expect(queue.current?.trackID == ids.last)
    }

    @Test func repeatAllWraps() {
        var queue = queue(startIndex: 4, repeatMode: .all)
        #expect(trackID(queue.advance(.trackEnded)) == ids[0])
        #expect(trackID(queue.goBack()) == ids[4])
    }

    @Test func repeatOneRestartsButStillAllowsSkipping() {
        var queue = queue(repeatMode: .one)
        #expect(queue.advance(.trackEnded) == .restartCurrent)
        #expect(trackID(queue.advance(.userSkipped)) == ids[1])
    }

    @Test func goingBackFromTheFirstSongRestartsIt() {
        var queue = queue()
        #expect(queue.goBack() == .restartCurrent)
        #expect(queue.current?.trackID == ids[0])
    }

    @Test func emptyQueueIsSafe() {
        var queue = PlaybackQueue()
        queue.load(trackIDs: [], startIndex: 3, shuffled: true)
        #expect(queue.advance(.userSkipped) == .endOfQueue)
        #expect(queue.goBack() == .endOfQueue)
        #expect(queue.current == nil)
        #expect(queue.upNext.isEmpty)
    }

    @Test(arguments: [0, 2, 4])
    func shuffledLoadStartsWithTheChosenSongAndKeepsEverySong(startIndex: Int) {
        let queue = queue(startIndex: startIndex, shuffled: true)
        #expect(queue.current?.trackID == ids[startIndex])
        #expect(queue.upNext.count == ids.count - 1)
        #expect(Set(queue.items.map(\.trackID)) == Set(ids))
    }

    @Test func turningShuffleOffRestoresTheOriginalOrder() {
        var queue = queue(startIndex: 2, shuffled: true)
        _ = queue.advance(.userSkipped)
        let current = queue.current
        queue.setShuffled(false)
        #expect(queue.items.map(\.trackID) == ids)
        #expect(queue.current == current)
    }

    @Test func turningShuffleOnKeepsWhatHasPlayed() {
        var queue = queue(startIndex: 1)
        queue.setShuffled(true)
        #expect(queue.items.prefix(2).map(\.trackID) == Array(ids.prefix(2)))
        #expect(Set(queue.upNext.map(\.trackID)) == Set(ids.suffix(3)))
    }

    @Test func playNextSurvivesTurningShuffleOff() {
        var queue = queue(startIndex: 1, shuffled: true)
        let inserted = UUID()
        queue.insertNext([inserted])
        #expect(queue.upNext.first?.trackID == inserted)
        queue.setShuffled(false)
        #expect(queue.upNext.first?.trackID == inserted)
    }

    @Test func reorderingUpNextUsesRelativeOffsets() {
        var queue = queue(startIndex: 1)
        queue.moveUpNext(fromOffsets: [2], toOffset: 0)
        #expect(queue.items.map(\.trackID) == [ids[0], ids[1], ids[4], ids[2], ids[3]])
        #expect(queue.current?.trackID == ids[1])
    }

    @Test func removingDeletedTracksKeepsTheCurrentItem() {
        var queue = queue(startIndex: 2)
        queue.removeUpcoming(trackIDs: [ids[0], ids[2], ids[4]])
        #expect(queue.items.map(\.trackID) == [ids[1], ids[2], ids[3]])
        #expect(queue.current?.trackID == ids[2])
    }

    @Test func sameTrackCanBeQueuedTwice() {
        var queue = queue()
        queue.append([ids[0]])
        #expect(queue.items.count == 6)
        #expect(Set(queue.items.map(\.id)).count == 6)
    }
}

struct RelocatingTests {
    // Expected values follow SwiftUI's `move(fromOffsets:toOffset:)`.
    @Test(arguments: [
        (IndexSet([0]), 3, "BCADE"),
        (IndexSet([3]), 1, "ADBCE"),
        (IndexSet([0, 2]), 5, "BDEAC"),
        (IndexSet([1, 4]), 0, "BEACD"),
        (IndexSet([2]), 2, "ABCDE"),
        (IndexSet([2]), 3, "ABCDE"),
        (IndexSet([9]), 0, "ABCDE"),
    ])
    func matchesSwiftUI(source: IndexSet, destination: Int, expected: String) {
        #expect(String(Array("ABCDE").relocating(fromOffsets: source, toOffset: destination)) == expected)
    }
}
