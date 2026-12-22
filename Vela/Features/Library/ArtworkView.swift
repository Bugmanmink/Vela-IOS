import SwiftUI
import UIKit

/// Square cover art, loaded at the size it is shown.
struct ArtworkView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale

    let reference: ArtworkReference?
    let size: CGFloat
    var cornerRadius: CGFloat?

    @State private var image: UIImage?

    private struct Request: Equatable {
        let reference: ArtworkReference?
        let pixelSize: Int
    }

    var body: some View {
        let request = Request(reference: reference, pixelSize: Int(size * displayScale))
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
        .clipShape(.rect(cornerRadius: cornerRadius ?? size * 0.14, style: .continuous))
        .accessibilityHidden(true)
        .task(id: request) {
            guard let reference = request.reference, request.pixelSize > 0 else {
                image = nil
                return
            }
            let loaded = await model.artworkStore.image(
                for: reference, maximumPixelSize: request.pixelSize
            )
            // A row can be reused for another song while its cover loads.
            if !Task.isCancelled { image = loaded }
        }
    }
}

extension Color {
    init(_ color: RGBColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: 1)
    }
}
