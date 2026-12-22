import AVFoundation
import Combine
import Foundation
import Observation

/// The audio engine. It owns the player and the queue, and is the only place playback changes.
@MainActor
@Observable
final class AudioPlayerManager {
    private(set) var queue = PlaybackQueue()
    private(set) var currentTrackID: UUID?
    /// What the person asked for. It stays true while the next song loads, so the play button
    /// doesn't flicker between songs.
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var outputName = ""
    /// Where the queue came from, such as a playlist's name.
    private(set) var queueTitle: String?
    private(set) var errorMessage: String?
    /// For binding to an alert. Closing the alert clears the message.
    var isErrorPresented: Bool {
        get { errorMessage != nil }
        set { if !newValue { errorMessage = nil } }
    }

    /// Whether the vocals are turned down.
    private(set) var isVocalReductionOn = false
    /// True if that can't work for this song, for example because it is mono.
    private(set) var isVocalReductionUnavailable = false

    var currentTrack: Track? { currentTrackID.flatMap { library.track($0) } }
    var remainingTime: TimeInterval { max(duration - currentTime, 0) }

    private let library: LibraryStore
    private let source: any PlaybackSource
    private let nowPlaying: NowPlayingCenter

    @ObservationIgnored private var player = AVPlayer()
    /// The previous song while it fades out under the next one.
    @ObservationIgnored private var fade: Fade?
    @ObservationIgnored private let vocalSwitch = VocalReductionSwitch()
    @ObservationIgnored private var session: AudioSessionController?
    @ObservationIgnored private var remoteCommands: RemoteCommandController?

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var playerSubscription: AnyCancellable?
    @ObservationIgnored private var itemSubscription: AnyCancellable?
    @ObservationIgnored private var endObserver: (any NSObjectProtocol)?

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Changes with every load, so late callbacks from the previous song can be ignored.
    @ObservationIgnored private var loadID = 0
    @ObservationIgnored private var seekID = 0
    @ObservationIgnored private var isSeeking = false
    /// A seek made before the song was ready. AVPlayer can't accept one until then.
    @ObservationIgnored private var pendingSeek: TimeInterval?
    @ObservationIgnored private var shouldResumeAfterInterruption = false
    @ObservationIgnored private var consecutiveFailures = 0

    private struct Fade {
        let outgoing: AVPlayer
        let task: Task<Void, Never>
    }

    /// Which way to keep looking when a song in the queue can't be played.
    private enum SkipDirection {
        case forward
        case backward
        /// The person picked this exact song, so show the problem and don't play something else.
        case none
    }

    init(library: LibraryStore, source: any PlaybackSource, artworkStore: ArtworkStore) {
        self.library = library
        self.source = source
        self.nowPlaying = NowPlayingCenter(artworkStore: artworkStore)
        observePlayer()

        let session = AudioSessionController { [weak self] event in
            self?.handle(event)
        }
        self.session = session
        outputName = session.outputName

        remoteCommands = RemoteCommandController(actions: .init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            togglePlayPause: { [weak self] in self?.togglePlayPause() },
            next: { [weak self] in self?.skipToNext() },
            previous: { [weak self] in self?.skipToPrevious() },
            seek: { [weak self] in self?.seek(to: $0) }
        ))
    }

    // MARK: Starting playback

    /// Replaces the queue and starts playing. Leave `index` out to start wherever the queue
    /// begins, which is a random song when shuffle is on.
    func play(
        _ trackIDs: [UUID],
        startingAt index: Int? = nil,
        shuffled: Bool? = nil,
        from title: String? = nil
    ) {
        guard !trackIDs.isEmpty else { return }
        queueTitle = title
        if let shuffled { library.updateSettings { $0.isShuffleEnabled = shuffled } }
        queue.repeatMode = library.settings.repeatMode
        queue.load(
            trackIDs: trackIDs,
            startIndex: index,
            shuffled: library.settings.isShuffleEnabled
        )
        consecutiveFailures = 0
        loadCurrentItem(onFailure: index == nil ? .forward : .none)
    }

    func jump(to itemID: PlaybackQueue.Item.ID) {
        consecutiveFailures = 0
        perform(queue.jump(to: itemID), onFailure: .none)
    }

    // MARK: Transport

    func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    func resume() {
        guard currentTrackID != nil else { return }
        errorMessage = nil
        if loadTask != nil {
            // Still finding the file. It starts by itself once it is ready.
            isPlaying = true
            updateNowPlaying()
            return
        }
        guard let item = player.currentItem, item.status != .failed else {
            consecutiveFailures = 0
            loadCurrentItem(onFailure: .none)
            return
        }
        if duration > 0, currentTime >= duration - 0.25 { seek(to: 0) }
        isPlaying = true
        startPlayer()
    }

    func pause() {
        endCrossfade()
        shouldResumeAfterInterruption = false
        isPlaying = false
        isBuffering = false
        player.pause()
        updateNowPlaying()
    }

    func skipToNext() {
        consecutiveFailures = 0
        let step = queue.advance(.userSkipped)
        if step == .endOfQueue {
            finishQueue()
        } else {
            perform(step, onFailure: .forward)
        }
    }

    /// Restarts the song, or goes to the previous one in the first three seconds.
    func skipToPrevious() {
        guard currentTime <= 3 else {
            seek(to: 0)
            return
        }
        consecutiveFailures = 0
        perform(queue.goBack(), onFailure: .backward)
    }

    func seek(to time: TimeInterval) {
        guard currentTrackID != nil else { return }
        endCrossfade()
        let target = duration > 0 ? min(max(time, 0), duration) : max(time, 0)
        currentTime = target

        guard let item = player.currentItem, item.status == .readyToPlay else {
            pendingSeek = target
            return
        }

        seekID += 1
        let thisSeek = seekID
        isSeeking = true
        Task {
            _ = await player.seek(
                to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
            guard thisSeek == seekID else { return }
            isSeeking = false
            updateNowPlaying()
        }
    }

    // MARK: Queue

    func setShuffle(_ isOn: Bool) {
        queue.setShuffled(isOn)
        library.updateSettings { $0.isShuffleEnabled = isOn }
    }

    func cycleRepeatMode() {
        queue.repeatMode = library.settings.repeatMode.next
        library.updateSettings { $0.repeatMode = queue.repeatMode }
        updateAutoPlay()
    }

    func setAutoPlay(_ isOn: Bool) {
        library.updateSettings { $0.isAutoPlayEnabled = isOn }
        updateAutoPlay()
    }

    /// Adds AutoPlay songs once nothing else is queued, or takes them out if they no longer apply.
    /// A repeating queue never runs out, so repeat switches them off.
    private func updateAutoPlay() {
        guard library.settings.isAutoPlayEnabled, queue.repeatMode == .off else {
            queue.removeUpcomingAutoPlay()
            return
        }
        guard queue.current != nil, queue.upNext.isEmpty else { return }
        var generator = SystemRandomNumberGenerator()
        queue.appendAutoPlay(AutoPlayPicker.pick(
            from: library.tracks.filter(library.hasPlayableFile),
            after: currentTrack,
            recentlyPlayed: Set(queue.items.suffix(50).map(\.trackID)),
            using: &generator
        ))
    }

    func playNext(_ trackIDs: [UUID]) {
        let wasEmpty = queue.isEmpty
        queue.insertNext(trackIDs)
        if wasEmpty { loadCurrentItem(onFailure: .forward) }
    }

    func addToQueue(_ trackIDs: [UUID]) {
        let wasEmpty = queue.isEmpty
        queue.append(trackIDs)
        if wasEmpty { loadCurrentItem(onFailure: .forward) }
    }

    func moveUpNext(fromOffsets source: IndexSet, toOffset destination: Int) {
        queue.moveUpNext(fromOffsets: source, toOffset: destination)
    }

    func removeUpNext(atOffsets offsets: IndexSet) {
        queue.removeUpNext(atOffsets: offsets)
        updateAutoPlay()
    }

    /// Call before deleting tracks, so the player isn't left holding a file that is gone.
    func prepareToDelete(_ trackIDs: Set<UUID>) {
        queue.removeUpcoming(trackIDs: trackIDs)
        if let currentTrackID, trackIDs.contains(currentTrackID) { stop() }
    }

    func stop() {
        endCrossfade()
        cancelLoad()
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue.clear()
        currentTrackID = nil
        queueTitle = nil
        isPlaying = false
        isBuffering = false
        currentTime = 0
        duration = 0
        nowPlaying.clear()
    }

    // MARK: Loading

    private func perform(_ step: PlaybackQueue.Step, onFailure direction: SkipDirection) {
        switch step {
        case .play:
            loadCurrentItem(onFailure: direction)
        case .restartCurrent:
            seek(to: 0)
            resume()
        case .endOfQueue:
            break
        }
    }

    private func cancelLoad() {
        loadID += 1
        loadTask?.cancel()
        loadTask = nil
        itemSubscription = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        pendingSeek = nil
        seekID += 1
        isSeeking = false
    }

    private func loadCurrentItem(
        onFailure direction: SkipDirection,
        playWhenReady: Bool = true,
        keepsCrossfade: Bool = false
    ) {
        if !keepsCrossfade { endCrossfade() }
        cancelLoad()
        player.pause()
        player.replaceCurrentItem(with: nil)
        guard let item = queue.current else { return stop() }
        guard let track = library.track(item.trackID) else {
            currentTrackID = nil
            recover(from: LibraryError.trackNotFound, direction: direction)
            return
        }

        currentTrackID = track.id
        currentTime = 0
        duration = track.duration
        isPlaying = playWhenReady
        isBuffering = playWhenReady && !keepsCrossfade
        isVocalReductionUnavailable = false
        errorMessage = nil
        updateAutoPlay()
        updateNowPlaying()

        let thisLoad = loadID
        loadTask = Task {
            do {
                let url = try await source.playableURL(for: track)
                guard thisLoad == loadID else { return }
                begin(url, for: track, direction: direction)
            } catch {
                guard thisLoad == loadID else { return }
                recover(from: error, direction: direction)
            }
        }
    }

    private func begin(_ url: URL, for track: Track, direction: SkipDirection) {
        loadTask = nil
        let item = AVPlayerItem(url: url)
        let thisLoad = loadID

        itemSubscription = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, thisLoad == self.loadID else { return }
                self.itemStatusChanged(to: status, track: track, direction: direction)
            }

        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, thisLoad == self.loadID else { return }
                self.trackDidEnd()
            }
        }

        if isVocalReductionOn { addVocalReduction(to: item) }
        player.replaceCurrentItem(with: item)
        if isPlaying { startPlayer() }
    }

    private func itemStatusChanged(
        to status: AVPlayerItem.Status,
        track: Track,
        direction: SkipDirection
    ) {
        switch status {
        case .readyToPlay:
            consecutiveFailures = 0
            if let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 {
                duration = seconds
            }
            if let pendingSeek {
                self.pendingSeek = nil
                seek(to: pendingSeek)
            }
            try? library.recordPlay(trackID: track.id)
            updateNowPlaying()
        case .failed:
            let reason = player.currentItem?.error?.localizedDescription ?? "The file couldn't be opened."
            recover(from: PlaybackError.playbackFailed(title: track.title, reason: reason), direction: direction)
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    /// Moves past a song that can't be played, stopping once the whole queue has been tried.
    private func recover(from error: any Error, direction: SkipDirection) {
        consecutiveFailures += 1
        let canKeepLooking = consecutiveFailures < queue.items.count

        let step: PlaybackQueue.Step = switch direction {
        case .forward where canKeepLooking: queue.advance(.userSkipped)
        case .backward where canKeepLooking: queue.goBack()
        default: .endOfQueue
        }

        if case .play = step {
            loadCurrentItem(onFailure: direction, playWhenReady: isPlaying, keepsCrossfade: true)
        } else {
            endCrossfade()
            cancelLoad()
            player.replaceCurrentItem(with: nil)
            isPlaying = false
            isBuffering = false
            errorMessage = error.localizedDescription
            updateNowPlaying()
        }
    }

    private func startPlayer() {
        do {
            try session?.activate()
            player.play()
        } catch {
            isPlaying = false
            errorMessage = "iOS wouldn't start audio: \(error.localizedDescription)"
        }
        updateNowPlaying()
    }

    private func trackDidEnd() {
        consecutiveFailures = 0
        let step = queue.advance(.trackEnded)
        if step == .endOfQueue {
            finishQueue()
        } else {
            perform(step, onFailure: .forward)
        }
    }

    /// Leaves the last song loaded and paused at the start, ready to play again.
    private func finishQueue() {
        pause()
        seek(to: 0)
    }

    // MARK: Crossfade

    private func startCrossfadeIfDue() {
        let length = library.settings.crossfadeDuration
        let remaining = duration - currentTime
        // Very short songs would spend their whole length fading.
        guard length > 0, fade == nil, isPlaying, duration > length * 2,
              remaining <= length, remaining > 0.5, queue.hasNextAfterCurrentEnds
        else { return }

        let outgoing = player
        stopObservingPlayer()
        _ = queue.advance(.trackEnded)
        player = AVPlayer()
        player.volume = 0
        observePlayer()
        fade = Fade(outgoing: outgoing, task: fadeTask(from: outgoing, to: player, lasting: remaining))
        consecutiveFailures = 0
        loadCurrentItem(onFailure: .forward, keepsCrossfade: true)
    }

    private func fadeTask(
        from outgoing: AVPlayer, to incoming: AVPlayer, lasting seconds: TimeInterval
    ) -> Task<Void, Never> {
        Task {
            let clock = ContinuousClock()
            let start = clock.now
            var progress = 0.0
            while progress < 1 {
                do {
                    try await Task.sleep(for: .milliseconds(40))
                } catch {
                    return // Something else ended this fade and has already tidied up.
                }
                progress = (clock.now - start) / .seconds(seconds)
                let volumes = CrossfadeCurve.volumes(at: progress)
                outgoing.volume = volumes.outgoing
                incoming.volume = volumes.incoming
            }
            endCrossfade()
        }
    }

    /// Drops the outgoing song and brings the current one to full volume.
    private func endCrossfade() {
        guard let fade else { return }
        self.fade = nil
        fade.task.cancel()
        fade.outgoing.pause()
        fade.outgoing.replaceCurrentItem(with: nil)
        player.volume = 1
    }

    // MARK: Vocals

    func setVocalReduction(_ isOn: Bool) {
        isVocalReductionOn = isOn
        vocalSwitch.isOn = isOn
        if isOn, let item = player.currentItem { addVocalReduction(to: item) }
    }

    /// Stays on the item once added. Turning Sing off then only makes it pass the sound through.
    private func addVocalReduction(to item: AVPlayerItem) {
        guard item.audioMix == nil else { return }
        let asset = item.asset
        let thisLoad = loadID
        Task {
            let mix = await VocalReductionTap.makeMix(for: asset, controlledBy: vocalSwitch)
            if let mix {
                if item.audioMix == nil { item.audioMix = mix.audioMix }
            } else if thisLoad == loadID {
                isVocalReductionUnavailable = true
            }
        }
    }

    // MARK: Watching the player

    /// The exact position, for lyrics. `currentTime` only changes four times a second.
    var livePosition: TimeInterval {
        guard !isSeeking, pendingSeek == nil, let item = player.currentItem, item.status == .readyToPlay else {
            return currentTime
        }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(seconds, 0) : currentTime
    }

    private func observePlayer() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.playerTimeChanged(to: time.seconds) }
        }

        playerSubscription = player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.isBuffering = self.isPlaying && status == .waitingToPlayAtSpecifiedRate
            }
    }

    private func stopObservingPlayer() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        playerSubscription = nil
    }

    private func playerTimeChanged(to seconds: TimeInterval) {
        guard !isSeeking, pendingSeek == nil, seconds.isFinite,
              player.currentItem?.status == .readyToPlay
        else { return }
        currentTime = max(seconds, 0)
        startCrossfadeIfDue()
    }

    private func updateNowPlaying() {
        guard let currentTrack else { return }
        nowPlaying.update(
            track: currentTrack,
            elapsed: currentTime,
            duration: duration,
            isPlaying: isPlaying
        )
    }

    // MARK: Interruptions and output changes

    private func handle(_ event: AudioSessionController.Event) {
        outputName = session?.outputName ?? ""
        switch event {
        case .interruptionBegan:
            let wasPlaying = isPlaying
            pause()
            shouldResumeAfterInterruption = wasPlaying
        case .interruptionEnded(let shouldResume):
            let resumes = shouldResume && shouldResumeAfterInterruption
            shouldResumeAfterInterruption = false
            if resumes { resume() }
        case .outputDisconnected:
            pause()
        case .outputChanged:
            break
        case .mediaServicesReset:
            rebuildPlayer()
        }
    }

    private func rebuildPlayer() {
        let position = currentTime
        let wasPlaying = isPlaying

        endCrossfade()
        cancelLoad()
        stopObservingPlayer()
        player = AVPlayer()
        observePlayer()

        guard currentTrackID != nil else { return }
        loadCurrentItem(onFailure: .none, playWhenReady: wasPlaying)
        seek(to: position)
    }
}
