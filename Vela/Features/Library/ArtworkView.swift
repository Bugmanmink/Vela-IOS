import SwiftUI
import UIKit

/// Square cover art, loaded at the size it is shown.
struct ArtworkView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale

    let reference: ArtworkReference?
    let size: CGFloat

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.quaternary)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.36, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.14, style: .continuous))
        .accessibilityHidden(true)
        .task(id: reference) {
            guard let reference else {
                image = nil
                return
            }
            image = await model.artworkStore.image(
                for: reference, maximumPixelSize: Int(size * displayScale)
            )
        }
    }
}
