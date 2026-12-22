import SwiftUI

/// Shows how far an import has got, above the mini-player.
struct ImportProgressBanner: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom) {
            if let progress = model.imports.progress {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Importing \(progress.completed + 1) of \(progress.total)")
                        .font(.subheadline.weight(.semibold))
                    ProgressView(value: Double(progress.completed), total: Double(progress.total))
                    Text(progress.currentFileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(16)
                .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }
}
