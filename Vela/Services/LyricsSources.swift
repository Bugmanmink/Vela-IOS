@preconcurrency import AVFoundation
import Foundation

/// The app's only connection to the internet. It sends a song's title, artist, album and length to
/// lrclib.net when lyrics are opened.
enum LyricsNetwork {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    static func fetch(_ url: URL) async throws -> LyricsService.Response {
        var request = URLRequest(url: url)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        // The service asks apps to say who they are.
        request.setValue(
            "Vela v\(version) (https://github.com/Bugmanmink/Vela-IOS)", forHTTPHeaderField: "User-Agent"
        )
        let (body, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        return LyricsService.Response(
            status: http?.statusCode ?? 0,
            body: body,
            retryAfter: http?.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
        )
    }
}

enum EmbeddedLyrics {
    /// Lyrics saved inside an audio file, synced or plain.
    static func read(from url: URL) async -> String? {
        if let flac = try? FLACMetadata.read(from: url) { return flac.lyrics }
        return try? await AVURLAsset(url: url).load(.lyrics)
    }
}
