@preconcurrency import AVFoundation
import MediaToolbox
import Synchronization

/// The Sing switch. The audio thread reads it, so it can't use a lock or the main actor.
final class VocalReductionSwitch: Sendable {
    private let value = Atomic<Bool>(false)

    var isOn: Bool {
        get { value.load(ordering: .relaxed) }
        set { value.store(newValue, ordering: .relaxed) }
    }
}

/// Runs `VocalReducer` on a song while AVPlayer plays it.
enum VocalReductionTap {
    /// An audio mix isn't changed once it has been made, so it is safe to hand to another actor.
    struct Mix: @unchecked Sendable {
        let audioMix: AVAudioMix
    }

    /// Returns `nil` if the song isn't stereo, because there is no center to take out.
    static func makeMix(for asset: AVAsset, controlledBy control: VocalReductionSwitch) async -> Mix? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let description = try? await track.load(.formatDescriptions).first,
              CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee.mChannelsPerFrame == 2,
              let tap = makeTap(controlledBy: control)
        else { return nil }

        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return Mix(audioMix: mix)
    }

    /// Lives as long as the tap does, and is only used on the audio thread.
    private final class State {
        let control: VocalReductionSwitch
        var reducer: VocalReducer?

        init(control: VocalReductionSwitch) {
            self.control = control
        }
    }

    private static func makeTap(controlledBy control: VocalReductionSwitch) -> MTAudioProcessingTap? {
        let state = Unmanaged.passRetained(State(control: control))
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: state.toOpaque(),
            init: { _, clientInfo, storage in
                storage.pointee = clientInfo
            },
            finalize: { tap in
                Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                let state = Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let isFloat = format.pointee.mFormatFlags & kAudioFormatFlagIsFloat != 0
                let isSupported = isFloat && format.pointee.mBitsPerChannel == 32
                    && format.pointee.mChannelsPerFrame == 2
                state.reducer = isSupported ? VocalReducer(sampleRate: format.pointee.mSampleRate) : nil
            },
            unprepare: { tap in
                let state = Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                state.reducer = nil
            },
            process: { tap, frameCount, _, bufferList, framesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap, frameCount, bufferList, flagsOut, nil, framesOut
                )
                guard status == noErr else { return }
                let state = Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                VocalReductionTap.process(bufferList, frameCount: framesOut.pointee, state: state)
            }
        )

        let created = createTap { output in
            MTAudioProcessingTapCreate(
                kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, output
            )
        }
        guard let tap = managed(created) else {
            state.release()
            return nil
        }
        return tap
    }

    private static func process(
        _ bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int, state: State
    ) {
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        let isOn = state.control.isOn
        if buffers.count == 2,
           let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
           let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) {
            state.reducer?.process(left: left, right: right, frameCount: frameCount, stride: 1, isOn: isOn)
        } else if buffers.count == 1, buffers[0].mNumberChannels == 2,
                  let samples = buffers[0].mData?.assumingMemoryBound(to: Float.self) {
            state.reducer?.process(left: samples, right: samples + 1, frameCount: frameCount, stride: 2, isOn: isOn)
        }
    }

    // Older iOS SDKs return the tap wrapped in `Unmanaged` and newer ones return it directly. The
    // compiler picks the matching `managed` below, so this builds with either.

    private static func createTap<Reference>(
        _ create: (UnsafeMutablePointer<Reference?>) -> OSStatus
    ) -> Reference? {
        var reference: Reference?
        return create(&reference) == noErr ? reference : nil
    }

    private static func managed(_ tap: Unmanaged<MTAudioProcessingTap>?) -> MTAudioProcessingTap? {
        tap?.takeRetainedValue()
    }

    private static func managed(_ tap: MTAudioProcessingTap?) -> MTAudioProcessingTap? {
        tap
    }
}
