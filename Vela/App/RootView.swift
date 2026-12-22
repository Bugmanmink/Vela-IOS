import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var isNowPlayingPresented = false
    @Namespace private var playerTransition

    private static let playerTransitionID = "player"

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
            tabs
        }
    }

    private var tabs: some View {
        TabView {
            Tab("Songs", systemImage: "music.note") {
                NavigationStack { SongListView() }
            }
            Tab("Playlists", systemImage: "music.note.list") {
                NavigationStack { PlaylistsView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // iOS draws this in Liquid Glass above the tab bar, and beside it once the bar shrinks.
        .tabViewBottomAccessory {
            MiniPlayerView { isNowPlayingPresented = true }
                .matchedTransitionSource(id: Self.playerTransitionID, in: playerTransition)
        }
        .fullScreenCover(isPresented: $isNowPlayingPresented) {
            NowPlayingView()
                .navigationTransition(.zoom(sourceID: Self.playerTransitionID, in: playerTransition))
        }
        // An alert can't open under Now Playing, so that screen shows playback problems itself.
        .modifier(LibraryAlerts(isActive: !isNowPlayingPresented))
        .modifier(PlaybackErrorAlert(isActive: !isNowPlayingPresented))
    }
}
