import SwiftUI

/// What plays next, and how songs follow each other. Songs can be dragged into a new order or
/// swiped away.
struct QueueView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let upNext = model.player.queue.upNext
        let chosen = upNext.filter { !$0.isAutoPlay }
        let automatic = upNext.filter(\.isAutoPlay)
        NavigationStack {
            List {
                if let track = model.player.currentTrack {
                    Section("Now Playing") {
                        SongRow(track: track, isCurrent: true, hasAudio: true)
                    }
                }
                Section("Up Next") {
                    if chosen.isEmpty {
                        Text(automatic.isEmpty ? "Nothing else is queued." : "AutoPlay takes over after this song.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(chosen) { row(for: $0) }
                        .onMove { model.player.moveUpNext(fromOffsets: $0, toOffset: $1) }
                        .onDelete { model.player.removeUpNext(atOffsets: $0) }
                }
                if !automatic.isEmpty {
                    Section("AutoPlay") {
                        ForEach(automatic) { row(for: $0) }
                            .onDelete { offsets in
                                model.player.removeUpNext(atOffsets: IndexSet(offsets.map { $0 + chosen.count }))
                            }
                    }
                }
                PlaybackOptions()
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

    @ViewBuilder
    private func row(for item: PlaybackQueue.Item) -> some View {
        if let track = model.library.track(item.trackID) {
            Button {
                model.player.jump(to: item.id)
            } label: {
                SongRow(track: track, isCurrent: false, hasAudio: model.library.hasPlayableFile(track))
            }
            .buttonStyle(.plain)
        }
    }
}

private struct PlaybackOptions: View {
    @Environment(AppModel.self) private var model
    @State private var isAutoPlayOn = false
    @State private var crossfade: TimeInterval = 0

    var body: some View {
        Section {
            Toggle("AutoPlay", systemImage: "infinity", isOn: $isAutoPlayOn)
            Picker("Crossfade", systemImage: "arrow.triangle.merge", selection: $crossfade) {
                ForEach(AppSettings.crossfadeChoices, id: \.self) { seconds in
                    Text(seconds == 0 ? "Off" : "\(Int(seconds)) seconds").tag(seconds)
                }
            }
        } header: {
            Text("Options")
        } footer: {
            Text("AutoPlay keeps playing songs from your library when the queue ends. It waits while repeat is on.")
        }
        .onAppear {
            isAutoPlayOn = model.library.settings.isAutoPlayEnabled
            crossfade = model.library.settings.crossfadeDuration
        }
        .onChange(of: isAutoPlayOn) { _, isOn in
            if isOn != model.library.settings.isAutoPlayEnabled { model.player.setAutoPlay(isOn) }
        }
        .onChange(of: crossfade) { _, seconds in
            model.library.updateSettings { $0.crossfadeDuration = seconds }
        }
    }
}
