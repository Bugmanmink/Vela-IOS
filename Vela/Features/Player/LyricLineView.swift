import SwiftUI

/// One line of lyrics. The current line fills in word by word, and others blur with distance.
struct LyricLineView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let line: LyricLine
    /// How many lines away the current one is. 0 means this is it.
    let distance: Int
    let isFollowing: Bool

    private var isActive: Bool { distance == 0 }

    var body: some View {
        Group {
            if isActive {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !model.player.isPlaying)) { _ in
                    face(at: model.player.livePosition)
                }
            } else {
                face(at: nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .scaleEffect(isActive || reduceMotion ? 1 : 0.95, anchor: .leading)
        .blur(radius: blurRadius)
        .opacity(opacity)
        .animation(.spring(duration: 0.45, bounce: 0.15), value: distance)
        .animation(.easeOut(duration: 0.25), value: isFollowing)
        .accessibilityLabel(line.isBreak ? "Instrumental break" : line.text)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    /// Everything is sharp while the person is scrolling, so they can read it.
    private var blurRadius: CGFloat {
        guard isFollowing, !isActive else { return 0 }
        return min(CGFloat(distance) * 1.3, 6)
    }

    private var opacity: Double {
        if isActive { return 1 }
        guard isFollowing else { return 0.65 }
        return max(0.55 - Double(distance) * 0.07, 0.18)
    }

    /// `time` is `nil` for lines that aren't being sung.
    @ViewBuilder
    private func face(at time: TimeInterval?) -> some View {
        if line.isBreak {
            BreakDots(progress: time.map { ($0 - line.start) / max(line.end - line.start, 1) } ?? 0)
        } else {
            Text(styledText(at: time))
                .font(.title.weight(.bold))
                .tracking(-0.5)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
        }
    }

    private func styledText(at time: TimeInterval?) -> AttributedString {
        guard let time else { return AttributedString(line.text) }
        var result = AttributedString()
        for word in line.words {
            var part = AttributedString(word.text)
            part.foregroundColor = Color.white.opacity(0.42 + 0.58 * word.progress(at: time))
            result += part
        }
        return result
    }
}

/// Three dots that fill up during a part with no singing.
private struct BreakDots: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 9) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(.white.opacity(0.3 + 0.7 * min(max(progress * 3 - Double(index), 0), 1)))
                    .frame(width: 11, height: 11)
            }
        }
        .frame(height: 34)
    }
}
