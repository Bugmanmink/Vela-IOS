import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.library.state {
        case .loading:
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView(
                "Your library couldn't be opened",
                systemImage: "externaldrive.badge.exclamationmark",
                description: Text(message)
            )
        case .ready:
            NavigationStack {
                SongListView()
            }
        }
    }
}
