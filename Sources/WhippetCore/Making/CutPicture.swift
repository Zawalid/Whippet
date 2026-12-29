import CoreGraphics
import Foundation
import ImageIO

/// Whether a picture's file ends before the picture does, as after a download that stopped. macOS shows the rest in grey
/// and does not say so, and a copy of that would look finished.
enum CutPicture {
    static func isCut(_ path: String, _ format: Make.Format?) -> Bool {
        guard let format, let data = try? Data(contentsOf: URL(filePath: path), options: .alwaysMapped) else { return false }
        return data.withUnsafeBytes { bytes in
            switch format {
            case .png: isCutPNG(bytes)
            // Some cameras forget the end mark. Then the last corner tells.
            case .jpeg: isCutJPEG(bytes) && endsGrey(data)
            case .heic: isCutHEIC(bytes)
            case .pdf: false
            }
        }
    }

    private static func number(_ bytes: UnsafeRawBufferPointer, _ at: Int, _ count: Int) -> Int { (0..<count).reduce(0) { $0 << 8 | Int(bytes[at + $1]) } }

    /// Parts that each say how long they are, up to one called IEND.
    private static func isCutPNG(_ bytes: UnsafeRawBufferPointer) -> Bool {
        var at = 8
        while at + 12 <= bytes.count {
            if number(bytes, at + 4, 4) == 0x4945_4E44 { return false }
            at += number(bytes, at, 4) + 12
        }
        return true
    }

    /// Parts as well, and then the picture itself up to its end mark. Some cameras put a film after that.
    private static func isCutJPEG(_ bytes: UnsafeRawBufferPointer) -> Bool {
        var at = 2
        while at + 4 <= bytes.count, bytes[at] == 0xFF {
            let kind = bytes[at + 1]
            if kind == 0xFF {
                at += 1
                continue
            }
            if kind == 0xDA {
                var from = at + 2
                while from < bytes.count, let found = memchr(bytes.baseAddress! + from, 0xFF, bytes.count - from) {
                    let place = found - UnsafeMutableRawPointer(mutating: bytes.baseAddress!)
                    if place + 1 < bytes.count, bytes[place + 1] == 0xD9 { return false }
                    from = place + 1
                }
                return true
            }
            at += 2 + number(bytes, at + 2, 2)
        }
        // Not built as expected, which says nothing about its end.
        return at >= bytes.count
    }

    /// macOS fills up what is missing of a picture with grey.
    private static func endsGrey(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 8, image.height > 8,
            // One that gets sharper with each part has a colour everywhere from the start, so it is not taken.
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], (facts[kCGImagePropertyJFIFDictionary] as? [CFString: Any])?[kCGImagePropertyJFIFIsProgressive] as? Bool != true,
            let corner = image.cropping(to: CGRect(x: image.width - 4, y: image.height - 4, width: 4, height: 4)),
            let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: image.colorSpace?.model == .rgb ? image.colorSpace! : CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return true }
        context.draw(corner, in: CGRect(x: 0, y: 0, width: 4, height: 4))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return true }
        return (0..<64).allSatisfy { $0 % 4 == 3 || abs(Int(bytes[$0]) - 128) <= 3 }
    }

    private static func isCutHEIC(_ bytes: UnsafeRawBufferPointer) -> Bool {
        var at = 0
        while at + 8 <= bytes.count {
            var size = number(bytes, at, 4)
            if size == 0 { return false }
            if size == 1 {
                guard at + 16 <= bytes.count, bytes[at + 8] < 0x40 else { return true }
                size = number(bytes, at + 8, 8)
            }
            if size < 8 { return false }
            if size > bytes.count - at { return true }
            at += size
        }
        return false
    }
}
