import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import Recognition

struct PhotoPreparationTests {
    @Test func aBigPhotoComesBackSmall() throws {
        let original = try jpeg(width: 3000, height: 2000)
        let prepared = try #require(PhotoPreparation.prepare(original))

        let size = try #require(pixelSize(of: prepared.jpeg))
        #expect(max(size.width, size.height) == 1024)
        #expect(size.width > size.height, "the shape stays as it was")
        #expect(prepared.jpeg.count < original.count)
    }

    @Test func aSmallPhotoIsLeftAtItsSize() throws {
        let prepared = try #require(PhotoPreparation.prepare(try jpeg(width: 400, height: 300)))
        let size = try #require(pixelSize(of: prepared.jpeg))
        #expect(size == CGSize(width: 400, height: 300))
    }

    @Test func theMomentItWasTakenIsRead() throws {
        let data = try jpeg(width: 600, height: 400, takenAt: "2026:09:19 20:14:33", offset: "+08:00")
        let prepared = try #require(PhotoPreparation.prepare(data))

        let taken = try #require(prepared.takenAt)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Singapore"))
        #expect(calendar.component(.hour, from: taken) == 20)
        #expect(calendar.component(.day, from: taken) == 19)
    }

    @Test func aPhotoWithoutAMomentIsStillFine() throws {
        let prepared = try #require(PhotoPreparation.prepare(try jpeg(width: 600, height: 400)))
        #expect(prepared.takenAt == nil)
    }

    @Test func rubbishIsNotAPhoto() {
        #expect(PhotoPreparation.prepare(Data("not a photo".utf8)) == nil)
    }

    /// A plain grey JPEG, optionally with the time it was taken.
    private func jpeg(width: Int, height: Int, takenAt: String? = nil, offset: String? = nil) throws -> Data {
        let context = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        var properties: [CFString: Any] = [:]
        if let takenAt {
            var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: takenAt]
            if let offset {
                exif[kCGImagePropertyExifOffsetTimeOriginal] = offset
            }
            properties[kCGImagePropertyExifDictionary] = exif
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return CGSize(width: width, height: height)
    }
}
