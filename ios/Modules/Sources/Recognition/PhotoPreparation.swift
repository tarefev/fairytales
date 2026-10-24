import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A photo ready to be sent and kept.
public struct PreparedPhoto: Hashable, Sendable {
    /// Small enough for a phone's connection; the model doesn't need more.
    public var jpeg: Data
    /// When the camera says it was taken. The strongest hint about when the food was eaten.
    public var takenAt: Date?

    public init(jpeg: Data, takenAt: Date?) {
        self.jpeg = jpeg
        self.takenAt = takenAt
    }
}

/// Turns what a camera or the photo library gives us into something we can send and store.
public enum PhotoPreparation {
    /// The longest side we keep. Food fills the frame, and more pixels buy nothing.
    public static let longestSide = 1024

    public static func prepare(_ data: Data, longestSide: Int = longestSide, quality: Double = 0.8) -> PreparedPhoto? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // Photos arrive sideways often enough that ignoring this would send them sideways.
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let jpeg = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        // The copy we send carries no location and no camera serial: only the food.
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }

        return PreparedPhoto(jpeg: jpeg as Data, takenAt: takenAt(in: source))
    }

    /// When the photo was taken, read from its own metadata.
    static func takenAt(in source: CGImageSource) -> Date? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        // The camera writes the time it showed, so read it in the phone's own zone,
        // unless the file says which zone that was.
        if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String,
           let zone = TimeZone(iso8601Offset: offset) {
            formatter.timeZone = zone
        } else {
            formatter.timeZone = .current
        }
        return formatter.date(from: text)
    }
}

extension TimeZone {
    /// Reads "+08:00" and "-05:00".
    fileprivate init?(iso8601Offset text: String) {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else { return nil }
        let sign = hours < 0 ? -1 : 1
        self.init(secondsFromGMT: hours * 3600 + sign * minutes * 60)
    }
}
