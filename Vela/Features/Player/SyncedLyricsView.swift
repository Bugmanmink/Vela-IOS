import SwiftUI

/// Lyrics that follow the music. Tap a line to jump to it, or scroll to look around.
struct SyncedLyricsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let lyrics: SyncedLyrics
    let source: FoundLyrics.Source

    @State private var activeIndex: Int?
    /// False while the person is reading somewhere else.
    @State private var isFollowing = true
    @State private var lineTaps = 0

    /// Lines light up slightly early, so the animation lands on the beat and not after it.
    private static let lead: TimeInterval = 0.18
    /// Where the current line sits, a little above the middle so more of what's next is visible.
    private static let anchor = UnitPoint(x: 0.5, y: 0.32)
    private static let returnDelay: Duration = .seconds(5)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(lyrics.lines) { line in
                        Button {
                            jump(to: line)
                        } label: {
                            LyricLineView(line: line, distance: distance(to: line), isFollowing: isFollowing)
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }
                    LyricsCredit(source: source)
                        .padding(.top, 24)
                }
                .padding(.vertical, 90)
            }
            .scrollIndicators(.hidden)
            .mask { LyricsFade() }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { isFollowing = false }
            }
            .onChange(of: activeIndex) { _, _ in follow(with: proxy) }
            .onChange(of: isFollowing) { _, _ in follow(with: proxy) }
            .onAppear {
                updateActiveLine()
                follow(with: proxy, animated: false)
            }
        }
        .overlay(alignment: .bottom) {
            if !isFollowing { returnButton }
        }
        .animation(.spring(duration: 0.3), value: isFollowing)
        .sensoryFeedback(.impact(weight: .light), trigger: lineTaps)
        // Catches seeking, including while paused.
        .onChange(of: model.player.currentTime) { _, _ in updateActiveLine() }
        // The player reports the time four times a second, which isn't exact enough for lyrics.
        .task(id: model.player.isPlaying) {
            while model.player.isPlaying, !Task.isCancelled {
                updateActiveLine()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        // Goes back to the current line after a while without scrolling.
        .modifier(ReturnTimer(isWaiting: !isFollowing, delay: Self.returnDelay) { isFollowing = true })
    }

    private var returnButton: some View {
        Button {
            isFollowing = true
        } label: {
            Label("Current Line", systemImage: "arrow.uturn.backward")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(height: 40)
                .contentShape(.capsule)
                .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .transition(.opacity)
    }

    private func distance(to line: LyricLine) -> Int {
        guard let activeIndex else { return line.id + 1 }
        return abs(line.id - activeIndex)
    }

    private func updateActiveLine() {
        let index = lyrics.lineIndex(at: model.player.livePosition + Self.lead)
        if index != activeIndex { activeIndex = index }
    }

    private func follow(with proxy: ScrollViewProxy, animated: Bool = true) {
        guard isFollowing else { return }
        let target = activeIndex ?? 0
        if animated, !reduceMotion {
            withAnimation(.spring(duration: 0.6, bounce: 0.12)) {
                proxy.scrollTo(target, anchor: Self.anchor)
            }
        } else {
            proxy.scrollTo(target, anchor: Self.anchor)
        }
    }

    private func jump(to line: LyricLine) {
        lineTaps += 1
        model.player.seek(to: line.start)
        isFollowing = true
        updateActiveLine()
    }
}

/// Runs an action after a wait. Scrolling again starts the wait over.
private struct ReturnTimer: ViewModifier {
    let isWaiting: Bool
    let delay: Duration
    let action: @MainActor () -> Void

    @State private var scrolls = 0

    private struct Wait: Equatable {
        let isWaiting: Bool
        let scrolls: Int
    }

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .idle { scrolls += 1 }
            }
            .task(id: Wait(isWaiting: isWaiting, scrolls: scrolls)) {
                guard isWaiting else { return }
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
                action()
            }
    }
}
