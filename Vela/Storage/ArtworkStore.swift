import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum ArtworkError: LocalizedError {
    case unreadableImage
    case couldNotEncode

    var errorDescription: String? {
        switch self {
        case .unreadableImage: "The cover image couldn't be read."
        case .couldNotEncode: "The cover image couldn't be saved."
        }
    }
}

/// Saves cover art and hands out images sized for where they are shown.
actor ArtworkStore {
    /// Covers are stored at this size at most. It is enough for a full-width cover on any iPhone.
    private static let maximumStoredPixelSize = 1400

    private let locations: LibraryLocations
    private let cache = NSCache<NSString, UIImage>()

    init(locations: LibraryLocations) {
        self.locations = locations
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    /// Saves image data as a JPEG named after its contents, so an album's songs share one file.
    func save(_ data: Data) throws -> ArtworkReference {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let fileName = "\(hash.prefix(32)).jpg"
        let destination = locations.artworkFile(named: fileName)
        if FileManager.default.fileExists(at: destination) {
            return ArtworkReference(fileName: fileName)
        }

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = Self.downsample(source, maximumPixelSize: Self.maximumStoredPixelSize)
        else {
            throw ArtworkError.unreadableImage
        }

        let output = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(
            output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
        ) else {
            throw ArtworkError.couldNotEncode
        }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary
        CGImageDestinationAddImage(encoder, image, options)
        guard CGImageDestinationFinalize(encoder) else { throw ArtworkError.couldNotEncode }

        try FileManager.default.createDirectory(
            at: locations.artworkDirectory, withIntermediateDirectories: true
        )
        try (output as Data).write(to: destination, options: .atomic)
        return ArtworkReference(fileName: fileName)
    }

    /// Returns the stored cover scaled to fit `maximumPixelSize`, or `nil` if there isn't one.
    func image(for reference: ArtworkReference, maximumPixelSize: Int) -> UIImage? {
        guard let fileName = reference.fileName else { return nil }
        let key = "\(fileName)@\(maximumPixelSize)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let url = locations.artworkFile(named: fileName)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = Self.downsample(source, maximumPixelSize: maximumPixelSize)
        else {
            return nil
        }
        let result = UIImage(cgImage: image)
        cache.setObject(result, forKey: key, cost: image.bytesPerRow * image.height)
        return result
    }

    private static func downsample(_ source: CGImageSource, maximumPixelSize: Int) -> CGImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
        ] as [CFString: Any] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}
