import SwiftUI

/// What plays next. Songs can be dragged into a new order or swiped away.
struct QueueView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let player = model.player
        NavigationStack {
            List {
                if let track = player.currentTrack {
                    Section("Now Playing") {
                        SongRow(track: track, isCurrent: true, hasAudio: true)
                    }
                }
                Section("Up Next") {
                    if player.queue.upNext.isEmpty {
                        Text("Nothing else is queued.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(player.queue.upNext) { item in
                        if let track = model.library.track(item.trackID) {
                            Button {
                                player.jump(to: item.id)
                            } label: {
                                SongRow(
                                    track: track,
                                    isCurrent: false,
                                    hasAudio: model.library.hasPlayableFile(track)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .onMove { player.moveUpNext(fromOffsets: $0, toOffset: $1) }
                    .onDelete { player.removeUpNext(atOffsets: $0) }
                }
            }
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
