import CoreGraphics
import FileIndex
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture to make others from.
struct Picture {
    typealias Problem = FileWork.Problem

    struct New {
        var data: Data
        var width: Int
        var height: Int
        var format: Make.Format
    }

    static let messageSide = 1600
    static let megabyte = 1_000_000

    let bytes: Int64
    /// As it is seen, whichever way the camera was held.
    let width: Int
    let height: Int
    let format: Make.Format?
    private let path: String
    private let source: CGImageSource
    private let index: Int
    private let facts: [CFString: Any]
    private let isTurned: Bool
    /// It moves, or has several pages.
    private let frames: Int
    private let isPaged: Bool

    private var isCut: Bool { CutPicture.isCut(path, format) }

    /// Says where it was taken.
    var hasPlace: Bool { facts[kCGImagePropertyGPSDictionary] != nil }

    init(_ path: String) throws(Problem) {
        guard let item = ItemFacts.read(path) else { throw .gone }
        if item.isCloudOnly { throw .cloudOnly }
        guard access(path, R_OK) == 0 else { throw FileWork.problem(errno, path) }
        guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0,
            case let index = CGImageSourceGetPrimaryImageIndex(source), let facts = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { throw .other("it is not a picture macOS can read") }
        let turn = facts[kCGImagePropertyOrientation] as? Int ?? 1
        (self.path, self.source, self.index, self.facts, bytes, isTurned) = (path, source, index, facts, item.size, turn != 1)
        (self.width, self.height) = turn >= 5 ? (height, width) : (width, height)
        let type = (CGImageSourceGetType(source) as String?).flatMap { UTType($0) }
        format = type == .jpeg ? .jpeg : type == .png ? .png : type == .heic || type == .heif ? .heic : nil
        isPaged = type == .tiff
        // Other kinds hold smaller copies of the same picture.
        frames = isPaged || type == .gif || type == .png || type == .webP ? CGImageSourceGetCount(source) : 1
    }

    // MARK: Making

    /// Fails when what comes out would be of no use.
    func make(_ make: Make, _ isStopped: () -> Bool = { false }) throws(Problem) -> New {
        if isCut { throw .other("it is damaged") }
        switch make {
        case .smaller(let size):
            if frames > 1 { throw .other(isPaged ? "it has several pages" : "it moves, and would stand still") }
            return try smaller(size, isStopped)
        case .convert(let format):
            if format == self.format { throw .other("it already is a \(format.word)") }
            if isPaged, frames > 1 { throw .other("it has several pages, which only a PDF can keep") }
            return try encode(try image(), as: format, quality: format == .heic ? 0.85 : 0.9)
        default: throw .other("it is a picture")
        }
    }

    private func smaller(_ size: Make.Smaller, _ isStopped: () -> Bool) throws(Problem) -> New {
        let longest = max(width, height)
        let none = Problem.other("it is that small already")
        switch size {
        case .message:
            let image = try image(longest: min(longest, Self.messageSide))
            let new = try encode(image, as: Self.isSeeThrough(image) ? .png : .jpeg, quality: 0.8)
            if new.data.count >= bytes { throw none }
            return new
        case .half:
            let image = try image(longest: max((longest + 1) / 2, 1))
            let new = try encode(image, as: kept(image), quality: 0.85)
            // One of few colours can weigh more with the softer edges it gets.
            if new.data.count >= bytes { throw none }
            return new
        case .megabyte:
            if bytes <= Self.megabyte { throw none }
            return try underMegabyte(isStopped)
        }
    }

    /// The largest that fits, or close to it: how much a picture weighs is only known once it is made.
    private func underMegabyte(_ isStopped: () -> Bool) throws(Problem) -> New {
        let limit = Double(Self.megabyte)
        var (scale, fits, tooLarge): (Double, Double, Double) = (1, 0, .infinity)
        var best: New?
        for turn in 0..<12 {
            if isStopped() { throw .stopped }
            // Each one is as large as a picture without its packing.
            let new: New = try autoreleasepool { () -> Swift.Result<New, Problem> in
                do throws(Problem) {
                    let image = try image(longest: max(Int(Double(max(width, height)) * scale), 1))
                    let format = kept(image)
                    // Without loss it weighs about what it does now, so there is no need to try that.
                    if turn == 0, format == .png, self.format == .png { return .success(New(data: Data(count: Int(bytes)), width: 0, height: 0, format: .png)) }
                    return .success(try encode(image, as: format, quality: 0.8))
                } catch { return .failure(error) }
            }.get()
            let ratio = (limit / Double(max(new.data.count, 1))).squareRoot()
            if new.data.count <= Self.megabyte {
                (best, fits) = (new, scale)
                if scale >= 1 || ratio < 1.08 { break }
                scale = min(scale * ratio * 0.98, tooLarge.isFinite ? (scale + tooLarge) / 2 : 1)
            } else {
                tooLarge = scale
                scale = max(scale * min(ratio * 0.97, 0.95), fits)
                if fits > 0 { scale = (fits + tooLarge) / 2 }
            }
            if best != nil, turn >= 6 || tooLarge - fits < 0.02 { break }
        }
        guard let best else { throw .other("it does not get that small") }
        return best
    }

    /// The kind it stays when it gets smaller. What macOS cannot write becomes a JPEG, or a PNG when one can see through it.
    private func kept(_ image: CGImage) -> Make.Format { format ?? (Self.isSeeThrough(image) ? .png : .jpeg) }

    /// Each page as a JPEG, and how large it is on paper.
    func pages(_ use: (Data, CGSize) throws(Problem) -> Void) throws(Problem) {
        if isCut { throw .other("it is damaged") }
        for page in 0..<(isPaged ? frames : 1) {
            let image = try image(page: isPaged ? page : nil)
            let new = try encode(image, as: .jpeg, quality: 0.85)
            // At the size it says it has, but no larger than a sheet of paper.
            let scale = min(72 / dpi, 842 / Double(max(new.width, new.height)))
            try use(new.data, CGSize(width: Double(new.width) * scale, height: Double(new.height) * scale))
        }
    }

    // MARK: Parts

    private var dpi: Double { (facts[kCGImagePropertyDPIWidth] as? Double).flatMap { $0 >= 36 && $0 <= 2400 ? $0 : nil } ?? 72 }

    /// The right way up, and no larger than asked.
    private func image(longest: Int? = nil, page: Int? = nil) throws(Problem) -> CGImage {
        let full = max(width, height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longest ?? 100_000, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceShouldCache: false,
        ]
        let index = page ?? index
        let isWhole = !isTurned && (longest ?? full) >= full
        guard let image = isWhole
            ? CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            : CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
        else { throw .other("it is damaged") }
        return image
    }

    private func encode(_ image: CGImage, as format: Make.Format, quality: Double) throws(Problem) -> New {
        let type: UTType = switch format {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        case .pdf: .pdf
        }
        var image = image
        let model = image.colorSpace?.model
        let isPlain = model == .rgb || model == .monochrome
        if format == .jpeg, Self.hasAlpha(image) || !isPlain { image = try Self.redrawn(image, onWhite: true) } else if !isPlain { image = try Self.redrawn(image, onWhite: false) }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw .other("macOS cannot make a \(format.word)") }
        var kept = keptFacts
        kept[kCGImageDestinationLossyCompressionQuality] = quality
        let shown = dpi * Double(max(image.width, image.height)) / Double(max(width, height))
        if facts[kCGImagePropertyDPIWidth] != nil { (kept[kCGImagePropertyDPIWidth], kept[kCGImagePropertyDPIHeight]) = (shown, shown) }
        CGImageDestinationAddImage(target, image, kept as CFDictionary)
        guard CGImageDestinationFinalize(target), data.length > 0 else { throw .other("macOS cannot make a \(format.word) of it") }
        return New(data: data as Data, width: image.width, height: image.height, format: format)
    }

    /// When it was taken and with what. Where, and what else may be in it, is left out by naming only these.
    private var keptFacts: [CFString: Any] {
        func only(_ name: CFString, _ keys: [CFString]) -> [CFString: Any] { (facts[name] as? [CFString: Any] ?? [:]).filter { keys.contains($0.key) } }
        var kept: [CFString: Any] = [:]
        let exif = only(kCGImagePropertyExifDictionary, [
            kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifDateTimeDigitized, kCGImagePropertyExifOffsetTime, kCGImagePropertyExifOffsetTimeOriginal,
            kCGImagePropertyExifOffsetTimeDigitized, kCGImagePropertyExifSubsecTimeOriginal, kCGImagePropertyExifSubsecTimeDigitized, kCGImagePropertyExifFNumber,
            kCGImagePropertyExifExposureTime, kCGImagePropertyExifISOSpeedRatings, kCGImagePropertyExifFocalLength, kCGImagePropertyExifLensModel,
        ])
        let tiff = only(kCGImagePropertyTIFFDictionary, [kCGImagePropertyTIFFDateTime, kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFCopyright, kCGImagePropertyTIFFArtist])
        if !exif.isEmpty { kept[kCGImagePropertyExifDictionary] = exif }
        if !tiff.isEmpty { kept[kCGImagePropertyTIFFDictionary] = tiff }
        return kept
    }

    private static func hasAlpha(_ image: CGImage) -> Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) }

    /// Many pictures could be see-through and are not, as screenshots.
    static func isSeeThrough(_ image: CGImage) -> Bool {
        guard hasAlpha(image) else { return false }
        let (width, height) = (image.width, image.height)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        else { return true }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let bytes = context.data else { return true }
        return UnsafeRawBufferPointer(start: bytes, count: width * height).contains { $0 < 250 }
    }

    private static func redrawn(_ image: CGImage, onWhite: Bool) throws(Problem) -> CGImage {
        let own = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        guard let space = own ?? CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: (onWhite ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)
        else { throw .other("it is too large") }
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        if onWhite {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(all)
        }
        context.draw(image, in: all)
        guard let new = context.makeImage() else { throw .other("it is too large") }
        return new
    }
}
