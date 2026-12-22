import Foundation
import MediaPlayer

/// Connects the Lock Screen, Control Center, headphone and car controls to the player.
@MainActor
final class RemoteCommandController {
    struct Actions: Sendable {
        let play: @MainActor @Sendable () -> Void
        let pause: @MainActor @Sendable () -> Void
        let togglePlayPause: @MainActor @Sendable () -> Void
        let next: @MainActor @Sendable () -> Void
        let previous: @MainActor @Sendable () -> Void
        let seek: @MainActor @Sendable (TimeInterval) -> Void
    }

    init(actions: Actions) {
        let center = MPRemoteCommandCenter.shared()
        Self.connect(center.playCommand, to: actions.play)
        Self.connect(center.pauseCommand, to: actions.pause)
        Self.connect(center.togglePlayPauseCommand, to: actions.togglePlayPause)
        Self.connect(center.nextTrackCommand, to: actions.next)
        Self.connect(center.previousTrackCommand, to: actions.previous)
        Self.connect(center.changePlaybackPositionCommand, to: actions.seek)

        // With these on, iOS shows 15-second skip buttons in place of next and previous.
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
    }

    // Apple doesn't promise which thread calls these handlers, so they are created outside the
    // main actor and hop onto it.
    private nonisolated static func connect(
        _ command: MPRemoteCommand,
        to action: @escaping @MainActor @Sendable () -> Void
    ) {
        command.isEnabled = true
        command.addTarget { _ in
            Task { @MainActor in action() }
            return .success
        }
    }

    private nonisolated static func connect(
        _ command: MPChangePlaybackPositionCommand,
        to action: @escaping @MainActor @Sendable (TimeInterval) -> Void
    ) {
        command.isEnabled = true
        command.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in action(position) }
            return .success
        }
    }
}
