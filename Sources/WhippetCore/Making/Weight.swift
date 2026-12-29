import FileIndex
import Foundation

/// What pictures are now, and what others made from them would weigh.
extension Making {
    /// More than this many are not all made only to weigh them.
    static let weighed = 24

    /// Read without unpacking them.
    public struct Look: Equatable, Sendable {
        public var bytes: Int64 = 0
        /// One of them says where it was taken.
        public var hasPlace = false
        var shapes: [Shape] = []
    }

    struct Shape: Hashable, Sendable {
        var width: Int
        var height: Int
        /// Nil for a kind macOS reads and does not write.
        var format: Make.Format?
    }

    public struct Weight: Equatable, Sendable {
        /// Nil when there is nothing to make.
        public var bytes: Int64?
        /// Worked out from some of them.
        public var isAbout = false
        /// What there is to say when nothing would be made.
        public var reason: String?
        var shapes: [Shape] = []

        public var words: String { bytes.map { (isAbout ? "about " : "") + Making.size($0) } ?? reason ?? "" }
    }

    /// Some of them, evenly from all.
    static func sample(_ paths: [String]) -> [String] {
        paths.count <= weighed ? paths : (0..<weighed).map { paths[$0 * paths.count / weighed] }
    }

    public static func look(_ paths: [String]) -> Look {
        var look = Look()
        for path in paths { look.bytes += ItemFacts.read(path)?.size ?? 0 }
        for picture in inParallel(sample(paths), { path in (try? Picture(path)).map { (Shape(width: $0.width, height: $0.height, format: $0.format), $0.hasPlace) } }) {
            guard let picture else { continue }
            look.shapes.append(picture.0)
            if picture.1 { look.hasPlace = true }
        }
        return look
    }

    /// Makes them and keeps nothing. Nil when it was stopped.
    public static func weigh(_ make: Make, _ paths: [String], isStopped: @escaping @Sendable () -> Bool) -> Weight? {
        typealias One = Swift.Result<(shape: Shape, bytes: Int64, before: Int64), Problem>
        let some = sample(paths)
        let all = inParallel(some) { path -> One in
            do throws(Problem) {
                if isStopped() { throw .stopped }
                let picture = try Picture(path)
                if make == .convert(.pdf) {
                    var bytes: Int64 = 1000
                    try picture.pages { data, _ in bytes += Int64(data.count) }
                    return .success((Shape(width: picture.width, height: picture.height, format: .pdf), bytes, picture.bytes))
                }
                let new = try picture.make(make, isStopped)
                return .success((Shape(width: new.width, height: new.height, format: new.format), Int64(new.data.count), picture.bytes))
            } catch { return .failure(error) }
        }
        if isStopped() { return nil }
        var (weight, before, refused): (Weight, Int64, [Problem]) = (Weight(), 0, [])
        for one in all {
            switch one {
            case .success(let one):
                weight.bytes = (weight.bytes ?? 0) + one.bytes
                before += one.before
                weight.shapes.append(one.shape)
            case .failure(let problem): refused.append(problem)
            }
        }
        if let bytes = weight.bytes, some.count < paths.count {
            // By what they weigh now, since large ones stay larger than small ones.
            let (now, seen) = (paths.reduce(0) { $0 + (ItemFacts.read($1)?.size ?? 0) }, some.reduce(0) { $0 + (ItemFacts.read($1)?.size ?? 0) })
            weight.bytes = Int64(Double(bytes) * Double(now) / Double(max(seen, 1)))
            weight.isAbout = true
        }
        if weight.bytes == nil {
            weight.reason = switch refused.first {
            case .cloudOnly: "In the cloud"
            case .other("it is that small already"): "Already small"
            default: "Not possible"
            }
        }
        return weight
    }
}

extension Make {
    /// `1600 × 1013, JPEG`: from how large the pictures are now, or once it is known, from what came out.
    public func line(_ look: Making.Look?, _ weight: Making.Weight?, count: Int) -> String? {
        let made = weight.flatMap { $0.shapes.isEmpty ? nil : $0.shapes }
        if self == .convert(.pdf) { return count > 1 ? "\(count) pages" : nil }
        guard case .smaller(let size) = self, let now = look?.shapes, !now.isEmpty else { return nil }
        let shapes = made ?? now.map { shape in
            let longest = max(shape.width, shape.height)
            let scale = switch size {
            case .message: min(1, Double(Picture.messageSide) / Double(longest))
            case .half: 0.5
            case .megabyte: 1.0
            }
            func scaled(_ side: Int) -> Int { max(Int((Double(side) * scale).rounded()), 1) }
            return Making.Shape(width: scaled(shape.width), height: scaled(shape.height), format: size == .message ? .jpeg : shape.format ?? .jpeg)
        }
        let kinds = Format.allCases.filter { format in shapes.contains { $0.format == format } }.map(\.word).joined(separator: " and ")
        let first = shapes[0]
        let isSame = shapes.allSatisfy { $0.width == first.width && $0.height == first.height } && (size != .megabyte || made != nil)
        let many = switch size {
        case .message: "Longest side \(Picture.messageSide)"
        case .half: "Half as wide and high"
        case .megabyte: "As large as fits"
        }
        return "\(isSame ? "\(first.width) \u{D7} \(first.height)" : many), \(kinds)"
    }
}
