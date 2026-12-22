@preconcurrency import AVFoundation
import Foundation

struct AudioMetadata: Sendable {
    var title: String
    var artist: String
    var albumTitle: String?
    var duration: TimeInterval
    var isExplicit: Bool
    var artwork: Data?
    var format: AudioFormatInfo
}

enum AudioMetadataError: LocalizedError {
    case notPlayable
    case protectedContent
    case noAudio

    var errorDescription: String? {
        switch self {
        case .notPlayable: "iOS can't play this file. It may be damaged or in an unsupported format."
        case .protectedContent: "This file is copy-protected, so only the app it came from can play it."
        case .noAudio: "This file has no audio in it."
        }
    }
}

/// Reads tags, cover art and format details from an audio file.
enum AudioMetadataReader {
    /// `originalFileName` fills in the title and artist when the file has no tags.
    static func read(url: URL, originalFileName: String) async throws -> AudioMetadata {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])

        let hasProtectedContent = try await asset.load(.hasProtectedContent)
        guard !hasProtectedContent else { throw AudioMetadataError.protectedContent }
        let isPlayable = try await asset.load(.isPlayable)
        guard isPlayable else { throw AudioMetadataError.notPlayable }
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            throw AudioMetadataError.noAudio
        }

        let descriptions = try await audioTrack.load(.formatDescriptions)
        var format = descriptions.first.map(formatInfo) ?? AudioFormatInfo(codec: .unknown)
        var duration = try await asset.load(.duration).seconds
        var tags = try await readTags(from: asset)

        if let flac = try FLACMetadata.read(from: url) {
            format.codec = .flac
            format.sampleRate = flac.sampleRate ?? format.sampleRate
            format.bitDepth = flac.bitDepth ?? format.bitDepth
            duration = flac.duration ?? duration
            tags.title = flac.title ?? tags.title
            tags.artist = flac.artist ?? tags.artist
            tags.albumTitle = flac.albumTitle ?? tags.albumTitle
            tags.artwork = flac.artwork ?? tags.artwork
            tags.isExplicit = tags.isExplicit || flac.isExplicit
        }

        let fromName = FileNameParser.parse(fileName: originalFileName)
        return AudioMetadata(
            title: tags.title ?? fromName.title,
            // With a tagged title, a guess from the file name is more likely wrong than right.
            artist: tags.artist ?? (tags.title == nil ? fromName.artist : nil) ?? "",
            albumTitle: tags.albumTitle,
            duration: duration.isFinite && duration > 0 ? duration : 0,
            isExplicit: tags.isExplicit,
            artwork: tags.artwork,
            format: format
        )
    }

    private struct Tags {
        var title: String?
        var artist: String?
        var albumTitle: String?
        var artwork: Data?
        var isExplicit = false
    }

    private static func readTags(from asset: AVURLAsset) async throws -> Tags {
        var tags = Tags()
        for item in try await asset.load(.commonMetadata) {
            switch item.commonKey {
            case .commonKeyTitle?:
                tags.title = try await text(of: item) ?? tags.title
            case .commonKeyArtist?:
                tags.artist = try await text(of: item) ?? tags.artist
            case .commonKeyAlbumName?:
                tags.albumTitle = try await text(of: item) ?? tags.albumTitle
            case .commonKeyArtwork?:
                if tags.artwork == nil { tags.artwork = try await item.load(.dataValue) }
            default:
                break
            }
        }

        for item in try await asset.load(.metadata) where !tags.isExplicit {
            switch item.identifier {
            case .iTunesMetadataContentRating?:
                // 1 and 4 both mean explicit; 2 means a clean version.
                if let rating = try await item.load(.numberValue)?.intValue {
                    tags.isExplicit = rating == 1 || rating == 4
                }
            case .id3MetadataUserText?:
                let attributes = try await item.load(.extraAttributes)
                if attributes?[.info] as? String == "ITUNESADVISORY" {
                    tags.isExplicit = try await text(of: item) == "1"
                }
            default:
                break
            }
        }
        return tags
    }

    private static func text(of item: AVMetadataItem) async throws -> String? {
        let value = try await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func formatInfo(_ description: CMFormatDescription) -> AudioFormatInfo {
        let codec: AudioCodec = switch CMFormatDescriptionGetMediaSubType(description) {
        case kAudioFormatMPEGLayer3: .mp3
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: .aac
        case kAudioFormatAppleLossless: .alac
        case kAudioFormatFLAC: .flac
        case kAudioFormatLinearPCM: .pcm
        default: .unknown
        }

        guard let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else {
            return AudioFormatInfo(codec: codec)
        }

        var bitDepth = Int(stream.mBitsPerChannel)
        if codec == .alac {
            // ALAC reports 0 bits per channel and puts the source depth in its format flags.
            bitDepth = switch stream.mFormatFlags {
            case 1: 16
            case 2: 20
            case 3: 24
            case 4: 32
            default: 0
            }
        }
        return AudioFormatInfo(
            codec: codec,
            sampleRate: stream.mSampleRate > 0 ? stream.mSampleRate : nil,
            bitDepth: bitDepth > 0 ? bitDepth : nil
        )
    }
}
