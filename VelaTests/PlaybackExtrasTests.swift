import Foundation
import Testing
@testable import Vela

struct AutoPlayQueueTests {
    private let ids = (0..<4).map { _ in UUID() }
    private let automatic = (0..<3).map { _ in UUID() }

    private func queue(startIndex: Int = 0) -> PlaybackQueue {
        var queue = PlaybackQueue()
        queue.load(trackIDs: ids, startIndex: startIndex, shuffled: false)
        queue.appendAutoPlay(automatic)
        return queue
    }

    @Test func chosenSongsAlwaysComeFirst() {
        var queue = queue(startIndex: 3)
        let added = UUID(), next = UUID()
        queue.append([added])
        queue.insertNext([next])
        #expect(queue.upNext.map(\.trackID) == [next, added] + automatic)
    }

    @Test func shuffleLeavesAutoPlayAtTheEnd() {
        var queue = queue()
        queue.setShuffled(true)
        #expect(queue.upNext.suffix(3).map(\.trackID) == automatic)
        #expect(Set(queue.upNext.prefix(3).map(\.trackID)) == Set(ids.dropFirst()))
        queue.append([ids[0]])
        queue.setShuffled(false)
        #expect(queue.items.map(\.trackID) == ids + [ids[0]] + automatic)
    }

    @Test func removingAutoPlayKeepsTheRest() {
        var queue = queue(startIndex: 1)
        queue.removeUpcomingAutoPlay()
        #expect(queue.items.map(\.trackID) == ids)
        #expect(queue.current?.trackID == ids[1])
    }

    @Test func anAutoPlaySongThatHasStartedStays() {
        var queue = queue(startIndex: 3)
        _ = queue.advance(.trackEnded)
        queue.removeUpcomingAutoPlay()
        #expect(queue.current?.trackID == automatic[0])
        #expect(queue.upNext.isEmpty)
    }

    @Test func knowsWhetherAnotherSongFollows() {
        var queue = PlaybackQueue()
        #expect(!queue.hasNextAfterCurrentEnds)
        queue.load(trackIDs: ids, startIndex: 3, shuffled: false)
        #expect(!queue.hasNextAfterCurrentEnds)
        queue.repeatMode = .all
        #expect(queue.hasNextAfterCurrentEnds)
        queue.repeatMode = .one
        #expect(!queue.hasNextAfterCurrentEnds)
        #expect(queue.current?.trackID == ids[3])
    }
}

struct AutoPlayPickerTests {
    private func track(_ title: String, artist: String, isFavorite: Bool = false) -> Track {
        Track(title: title, artist: artist, isFavorite: isFavorite, origin: .localFile)
    }

    @Test func neverPicksTheCurrentSongOrRepeatsItself() {
        let tracks = (0..<30).map { track("\($0)", artist: "A") }
        var generator = SystemRandomNumberGenerator()
        let picks = AutoPlayPicker.pick(from: tracks, after: tracks[0], recentlyPlayed: [tracks[1].id], using: &generator)
        #expect(picks.count == AutoPlayPicker.batchSize)
        #expect(Set(picks).count == picks.count)
        #expect(!picks.contains(tracks[0].id))
        #expect(!picks.contains(tracks[1].id))
    }

    @Test func reusesSongsWhenEverythingHasPlayed() {
        let tracks = (0..<3).map { track("\($0)", artist: "A") }
        var generator = SystemRandomNumberGenerator()
        let picks = AutoPlayPicker.pick(from: tracks, after: tracks[0], recentlyPlayed: Set(tracks.map(\.id)), using: &generator)
        #expect(Set(picks) == [tracks[1].id, tracks[2].id])
        #expect(AutoPlayPicker.pick(from: [tracks[0]], after: tracks[0], recentlyPlayed: [], using: &generator).isEmpty)
    }

    @Test func leansTowardsTheSameArtist() {
        let current = track("Now", artist: "A & B")
        let tracks = [track("Same", artist: "B")] + (0..<3).map { track("\($0)", artist: "Other") }
        var generator = SystemRandomNumberGenerator()
        let firsts = (0..<2_000).count { _ in
            AutoPlayPicker.pick(from: tracks, after: current, recentlyPlayed: [], count: 1, using: &generator) == [tracks[0].id]
        }
        // A weight of 3 against three songs of weight 1 should win half the time, not a quarter.
        #expect((850...1_150).contains(firsts))
    }
}

struct CrossfadeTests {
    @Test func loudnessStaysSteady() {
        for step in 0...20 {
            let volumes = CrossfadeCurve.volumes(at: Double(step) / 20)
            let power = volumes.outgoing * volumes.outgoing + volumes.incoming * volumes.incoming
            #expect(abs(power - 1) < 0.001)
        }
        #expect(CrossfadeCurve.volumes(at: -1) == (1, 0))
        #expect(CrossfadeCurve.volumes(at: 5).incoming == 1)
    }

    @Test func settingsStayInRangeAndOldFilesStillOpen() throws {
        var settings = AppSettings(crossfadeDuration: 99)
        #expect(settings.crossfadeDuration == 12)
        settings.crossfadeDuration = -3
        #expect(settings.crossfadeDuration == 0)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"repeatMode":"all","isShuffleEnabled":true}"#.utf8))
        #expect(old == AppSettings(repeatMode: .all, isShuffleEnabled: true))
        #expect(!old.isAutoPlayEnabled)
    }
}

struct VocalReducerTests {
    /// Plays a second of tones through the reducer and returns how loud each channel is afterwards,
    /// compared with before.
    private func gain(frequency: Double, left: Float, right: Float, isOn: Bool = true, stride: Int = 1) -> (left: Float, right: Float) {
        let rate = 44_100.0
        let count = 44_100
        var samples = [Float](repeating: 0, count: count * 2)
        let offset = stride == 1 ? count : 1
        for frame in 0..<count {
            let value = Float(sin(2 * .pi * frequency * Double(frame) / rate))
            samples[frame * stride] = value * left
            samples[frame * stride + offset] = value * right
        }
        var reducer = VocalReducer(sampleRate: rate)
        samples.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            // Real audio arrives in small pieces.
            for start in Swift.stride(from: 0, to: count, by: 512) {
                reducer.process(
                    left: base + start * stride, right: base + offset + start * stride,
                    frameCount: min(512, count - start), stride: stride, isOn: isOn
                )
            }
        }
        // The first half is left out, so the fade and the filter have settled.
        func level(_ channel: Int) -> Float {
            let values = (count / 2..<count).map { samples[$0 * stride + channel * offset] }
            return (values.reduce(0) { $0 + $1 * $1 } / Float(values.count) * 2).squareRoot()
        }
        return (level(0), level(1))
    }

    @Test(arguments: [1, 2])
    func centeredVoicesGetMuchQuieter(stride: Int) {
        for frequency in [400.0, 1_000, 3_000] {
            #expect(gain(frequency: frequency, left: 1, right: 1, stride: stride).left < 0.25)
        }
    }

    @Test func bassIsKept() {
        #expect(gain(frequency: 55, left: 1, right: 1).left > 0.9)
    }

    @Test func sideSoundsAreKept() {
        let wide = gain(frequency: 1_000, left: 1, right: -1)
        #expect(abs(wide.left - 1) < 0.01)
        #expect(abs(wide.right - 1) < 0.01)
    }

    @Test func nothingChangesWhenItIsOff() {
        #expect(gain(frequency: 1_000, left: 1, right: 1, isOn: false).left == gain(frequency: 1_000, left: 1, right: -1).left)
    }

    @Test func switchingDoesNotClick() {
        var reducer = VocalReducer(sampleRate: 44_100)
        var left = [Float](repeating: 0, count: 8_000)
        for frame in left.indices { left[frame] = Float(sin(2 * .pi * 300 * Double(frame) / 44_100)) }
        var right = left
        for (start, isOn) in [(0, false), (2_000, true), (6_000, false)] {
            let frames = start == 2_000 ? 4_000 : 2_000
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    guard let l = l.baseAddress, let r = r.baseAddress else { return }
                    reducer.process(left: l + start, right: r + start, frameCount: frames, stride: 1, isOn: isOn)
                }
            }
        }
        let largestJump = zip(left, left.dropFirst()).map { abs($1 - $0) }.max() ?? 1
        // The tone itself moves by at most 0.043 from one sample to the next.
        #expect(largestJump < 0.05)
    }
}

struct MeshDriftTests {
    @Test func theMeshAlwaysCoversTheScreen() {
        for second in stride(from: 0.0, to: 600, by: 0.7) {
            let points = MeshDrift.points(at: 800_000_000 + second)
            #expect(points.count == 9)
            #expect(points.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
            #expect([points[0], points[2], points[6], points[8]] == [[0, 0], [1, 0], [0, 1], [1, 1]])
            #expect(points[1].y == 0 && points[7].y == 1 && points[3].x == 0 && points[5].x == 1)
        }
    }

    @Test func meshColorsFitAnyPalette() throws {
        let gray = try #require(ArtworkPalette(rgbaPixels: [128, 128, 128, 255]))
        #expect(gray.colors.count == 1)
        for palette in [gray, .fallback] {
            #expect(palette.meshColors.count == 9)
            #expect(palette.meshColors.allSatisfy { 1.05 / ($0.luminance + 0.05) >= 7 })
        }
    }
}
