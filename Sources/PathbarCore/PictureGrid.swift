import CoreGraphics
import FileIndex
import Foundation

/// The rules for showing a list as pictures. The same rows in the same order, only placed otherwise.
public enum PictureGrid {
    /// How many are in a row when the grid has the whole panel. Fewer is larger.
    public static let sizes = 3...8
    public static let normalSize = 5
    /// From this many on there is no room for names.
    static let bare = 7
    public static let gap: CGFloat = 2

    // MARK: When

    /// Films that can be shown by one of their frames.
    private static let films: Set<String> = ["mov", "mp4", "m4v"]

    public enum Sort: Sendable { case picture, film, other }

    public static func sort(of name: String) -> Sort {
        if SearchFilter.isPicture(name) { return .picture }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return .other }
        return films.contains(name[name.index(after: dot)...].lowercased()) ? .film : .other
    }

    /// Whether a folder is best shown as pictures: at least four, and most of its files.
    public static func suits(_ contents: FolderContents) -> Bool {
        var (pictures, files) = (0, 0)
        for item in contents.items where !item.isFolder && !item.isHidden {
            files += 1
            if SearchFilter.isPicture(item.name) { pictures += 1 }
        }
        return pictures >= 4 && pictures * 10 >= files * 6
    }

    // MARK: Sizes

    /// How one place in the grid is divided.
    public struct Tile: Equatable, Sendable {
        public var columns: Int
        public var width: CGFloat
        public var height: CGFloat
        /// Where the picture goes, whole and in the middle.
        public var cell: CGRect
        public var isBare: Bool

        public init(columns: Int, width: CGFloat, height: CGFloat, cell: CGRect, isBare: Bool) {
            (self.columns, self.width, self.height, self.cell, self.isBare) = (columns, width, height, cell, isBare)
        }
    }

    /// `showsLines` when each picture has the line below it that says what was looked for.
    public static func tile(size: Int, across width: CGFloat, isBeside: Bool, showsLines: Bool) -> Tile {
        // What was found has to be read, so those are larger.
        let wanted = min(max(showsLines ? min(size - 1, 6) : size, sizes.lowerBound), sizes.upperBound)
        var columns = wanted
        // Beside the preview there is less room, and more of it once the line between them is dragged.
        if isBeside { columns = min(max(Int((Double(wanted) / 2 * max(width / 334, 1)).rounded()), 2), wanted) }
        let isBare = !showsLines && size >= bare
        let across = ((width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
        let edge: CGFloat = isBare ? 4 : 6
        let inner = max(across - 2 * edge, 1)
        // Most screens are wider than high. Beside the preview they are small, so there they get more height.
        let high = (inner * (isBeside ? 0.8 : 0.655)).rounded()
        let cell = CGRect(x: edge, y: edge, width: inner, height: high)
        return Tile(columns: columns, width: across, height: cell.maxY + (isBare ? edge : showsLines ? 42 : 26), cell: cell, isBare: isBare)
    }

    /// The next size that looks another way, or nil at the last one.
    public static func size(after size: Int, larger: Bool, across width: CGFloat, isBeside: Bool, showsLines: Bool) -> Int? {
        func tile(_ size: Int) -> Tile { Self.tile(size: size, across: width, isBeside: isBeside, showsLines: showsLines) }
        var next = size + (larger ? -1 : 1)
        while sizes.contains(next) {
            if tile(next) != tile(size) { return next }
            next += larger ? -1 : 1
        }
        return nil
    }

    // MARK: Moving

    /// The nearest place in the row above or below, `across` from the left. Nil past the first and the last row.
    /// `places` go from left to right and then down.
    public static func next(from index: Int, down: Bool, across: CGFloat, in places: [CGRect]) -> Int? {
        guard places.indices.contains(index) else { return nil }
        let step = down ? 1 : -1
        var next = index
        while places.indices.contains(next), places[next].minY == places[index].minY { next += step }
        guard places.indices.contains(next) else { return nil }
        let row = places[next].minY
        var best = next
        while places.indices.contains(next), places[next].minY == row {
            if abs(places[next].midX - across) < abs(places[best].midX - across) { best = next }
            next += step
        }
        return best
    }

    // MARK: Names

    private static let pictures: Set<String> = [".png", ".jpg", ".jpeg", ".heic", ".heif", ".tiff", ".webp"]

    /// What to write under each picture, section by section. Names that begin alike, as those of screenshots do, are said
    /// without that and without their ending, unless two would then be the same. Only whole words are left out, so `IMG_2041.heic` stays as it is.
    public static func captions(_ sections: [[String]]) -> [[String]] {
        struct Name {
            var stem: Substring
            var ending: Substring
            var words: [Substring]
        }
        func taken(_ name: String) -> Name {
            let dot = name.lastIndex(of: ".").flatMap { $0 == name.startIndex ? nil : $0 } ?? name.endIndex
            let stem = name[..<dot]
            return Name(stem: stem, ending: name[dot...], words: stem.split(whereSeparator: \.isWhitespace))
        }
        /// How many words they all begin with, leaving at least one.
        func shared(_ names: [Name]) -> Int {
            guard names.count > 1, let first = names.first, names.allSatisfy({ $0.ending == first.ending }) || names.allSatisfy({ pictures.contains($0.ending.lowercased()) }) else { return 0 }
            var count = names.map(\.words.count).min().map { max($0 - 1, 0) } ?? 0
            for name in names { while count > 0, name.words[..<count] != first.words[..<count] { count -= 1 } }
            return count
        }
        func key(_ name: Name) -> Substring { name.words.first ?? "" }
        let names = sections.map { $0.map(taken) }
        // One that is alone on its day is shortened as those of the other days are.
        var elsewhere: [Substring: Int] = [:]
        let groups = names.map { Dictionary(grouping: $0, by: key).mapValues(shared) }
        for group in groups { for (word, count) in group where count > 0 { elsewhere[word] = min(elsewhere[word] ?? .max, count) } }
        let whole = Dictionary(grouping: names.joined(), by: key).mapValues(shared)
        return zip(sections, zip(names, groups)).map { full, section in
            let (names, groups) = section
            let short = zip(full, names).map { full, name -> (String, Substring)? in
                let word = key(name)
                var count = groups[word] ?? 0
                if count == 0 { count = elsewhere[word] ?? whole[word] ?? 0 }
                guard count > 0, name.words.count > count else { return nil }
                return (String(name.stem[name.words[count].startIndex...]), name.ending)
            }
            // The same picture as a PNG and as a JPEG says which it is.
            let twice = Dictionary(short.compactMap { $0.map { ($0.0, 1) } }, uniquingKeysWith: +)
            return zip(full, short).map { full, short in short.map { twice[$0.0] == 1 ? $0.0 : $0.0 + $0.1 } ?? full }
        }
    }
}
