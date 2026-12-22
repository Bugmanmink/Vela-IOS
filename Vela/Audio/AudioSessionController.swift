import AVFoundation
import Foundation

/// Sets up background audio and reports calls, unplugged headphones and output changes.
@MainActor
final class AudioSessionController {
    enum Event: Sendable {
        case interruptionBegan
        case interruptionEnded(shouldResume: Bool)
        /// The headphones or speaker in use went away, so playback should pause.
        case outputDisconnected
        case outputChanged
        /// iOS restarted its audio system, so players have to be created again.
        case mediaServicesReset
    }

    private let session = AVAudioSession.sharedInstance()
    private let onEvent: @MainActor @Sendable (Event) -> Void
    private var observers: [any NSObjectProtocol] = []

    init(onEvent: @escaping @MainActor @Sendable (Event) -> Void) {
        self.onEvent = onEvent
        observeSession()
    }

    /// The name of the current output, for example "AirPods Pro".
    var outputName: String {
        session.currentRoute.outputs.first?.portName ?? ""
    }

    /// Call right before playing. Doing it earlier would stop other apps' audio for no reason.
    func activate() throws {
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
        try session.setActive(true)
    }

    private func observeSession() {
        observe(AVAudioSession.interruptionNotification) { notification in
            guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType)
            else { return nil }
            switch type {
            case .began:
                return .interruptionBegan
            case .ended:
                let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                return .interruptionEnded(shouldResume: options.contains(.shouldResume))
            @unknown default:
                return nil
            }
        }

        observe(AVAudioSession.routeChangeNotification) { notification in
            let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
            return reason == .oldDeviceUnavailable ? .outputDisconnected : .outputChanged
        }

        observe(AVAudioSession.mediaServicesWereResetNotification) { _ in .mediaServicesReset }
    }

    /// `Notification` can't cross into the main actor, so `makeEvent` first turns it into a
    /// plain value.
    private func observe(
        _ name: Notification.Name,
        makeEvent: @escaping @Sendable (Notification) -> Event?
    ) {
        let onEvent = onEvent
        let observer = NotificationCenter.default.addObserver(
            forName: name, object: nil, queue: .main
        ) { notification in
            guard let event = makeEvent(notification) else { return }
            MainActor.assumeIsolated { onEvent(event) }
        }
        observers.append(observer)
    }
}
