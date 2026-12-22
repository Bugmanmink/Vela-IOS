import AVKit
import MediaPlayer
import SwiftUI

/// The iPhone's own volume. It stays in step with the side buttons, and doesn't show up in the
/// Simulator.
struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = .white
        // Deprecated, but it is still the only way to hide the second AirPlay button that
        // MPVolumeView draws. Vela has its own.
        view.showsRouteButton = false
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

/// Apple's AirPlay and Bluetooth picker.
struct AudioRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
