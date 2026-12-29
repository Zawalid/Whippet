import FileIndex
import Foundation
import WhippetCore
import Synchronization

extension InsideHit {
    /// The same line for other words, when it says all of those too. So that what is shown does not go away between two letters.
    public func says(_ query: InsideQuery) -> InsideHit? {
        guard query.words.allSatisfy({ !InsideQuery.places(of: $0, in: text).isEmpty }) else { return nil }
        var hit = self
        hit.marks = query.places(in: text)
        return hit
    }
}

public enum InsideSearch {
    /// Asks the index, and reads what it names to be sure.
    public static func everywhere(
        _ query: InsideQuery, in store: InsideStore, under folder: String? = nil, limit: Int, filter: SearchFilter? = nil, patience: Duration = .milliseconds(400), isOutdated: @Sendable () -> Bool = { false }
    ) -> InsideFound {
        var found = InsideFound()
        let start = ContinuousClock.now
        let candidates = store.candidates(query, under: folder, isWanted: { date in filter.map { isWithin($0, Date(timeIntervalSince1970: Double(date))) } ?? true }, isOutdated: isOutdated)
        // Leaving out by the ending is quick, so all of them can be tried.
        let isPicky = filter.map { !$0.endings.isEmpty || $0.isImage } ?? false
        for kind in InsideKind.allCases {
            let ids = candidates[kind] ?? []
            found.possible += ids.count
            var hits: [InsideHit] = []
            var at = 0
            // The index names some that do not say it. Words that are common on their own can make that many.
            while at < ids.count, hits.count < limit, isPicky || at < limit * 40, !isOutdated(), hits.isEmpty && (isPicky ? start.duration(to: .now) < .seconds(1) : at < limit * 8) || start.duration(to: .now) < patience {
                let batch = Array(ids[at..<min(at + max(limit, 16), ids.count)])
                at += batch.count
                hits += parallel(batch) { id in
                    store.path(id).flatMap { isKept($0, kind, filter) ? read($0, kind, query, store: store) : nil }
                }
            }
            if at < ids.count { found.isMore = true }
            found.hits += sorted(hits).prefix(limit)
        }
        return found
    }

    /// Reads the files of a folder themselves, so it is right whatever the index knows.
    public static func on(
        _ files: [IndexedFile], _ query: InsideQuery, store: InsideStore?, rules: InsideRules, limit: Int, filter: SearchFilter? = nil, patience: Duration = .seconds(3), isOutdated: @Sendable () -> Bool = { false }
    ) -> InsideFound {
        let (start, isLate) = (ContinuousClock.now, Flagged())
        let all = parallel(files) { file -> InsideHit? in
            let path = file.path
            guard !isOutdated(), let kind = rules.kind(path), isKept(path, kind, filter), filter.map({ isWithin($0, Date(timeIntervalSince1970: Double(file.changed))) }) ?? true else { return nil }
            // Long documents that were never read before.
            func isOver() -> Bool {
                guard start.duration(to: .now) > patience else { return isOutdated() }
                isLate.set()
                return true
            }
            return isOver() ? nil : read(path, kind, query, store: store, isOver: isOver)
        }
        var found = InsideFound(isMore: isLate.value, possible: files.count)
        for kind in InsideKind.allCases {
            let hits = sorted(all.filter { $0.kind == kind })
            found.hits += hits.prefix(limit)
            if hits.count > limit { found.isMore = true }
        }
        return found
    }

    /// The words together first, and then what changed last.
    private static func sorted(_ hits: [InsideHit]) -> [InsideHit] { hits.sorted { ($0.isTogether ? 1 : 0, $0.changed, $1.path) > ($1.isTogether ? 1 : 0, $1.changed, $0.path) } }

    private final class Flagged: Sendable {
        private let state = Mutex(false)
        var value: Bool { state.withLock { $0 } }
        func set() { state.withLock { $0 = true } }
    }

    private static func parallel<Item: Sendable>(_ items: [Item], _ work: @Sendable (Item) -> InsideHit?) -> [InsideHit] {
        let found = Mutex<[InsideHit]>([])
        // Not one by one: most of them say nothing, and taking turns costs more than looking.
        let step = max(items.count / 64, 1)
        DispatchQueue.concurrentPerform(iterations: (items.count + step - 1) / step) { part in
            let hits = items[part * step..<min((part + 1) * step, items.count)].compactMap(work)
            if !hits.isEmpty { found.withLock { $0 += hits } }
        }
        return found.withLock { $0 }
    }

    /// By what names say too: the later of when it was changed and when it came here.
    private static func isWithin(_ filter: SearchFilter, _ date: Date) -> Bool { date >= filter.since ?? .distantPast && date < filter.before ?? .distantFuture }

    private static func isKept(_ path: String, _ kind: InsideKind, _ filter: SearchFilter?) -> Bool {
        guard let filter else { return true }
        return !filter.isFolder && (!filter.isImage || kind == .screenshot) && (filter.endings.isEmpty || filter.endings.contains((path as NSString).pathExtension.lowercased()))
    }

    private static func read(_ path: String, _ kind: InsideKind, _ query: InsideQuery, store: InsideStore?, isOver: () -> Bool = { false }) -> InsideHit? {
        guard let facts = ItemFacts.read(path), !facts.isFolder else { return nil }
        let changed = facts.changed
        let isSlow = kind == .screenshot || InsideKind.packed.contains((path as NSString).pathExtension.lowercased())
        // Pictures take too long to read while someone waits.
        guard let text = isSlow ? store?.kept(path, notOlderThan: changed) ?? (kind == .screenshot ? nil : FileText.read(path, isOver: isOver)) : FileText.read(path) else { return nil }
        return hit(path, kind, changed, text, query)
    }

    static func hit(_ path: String, _ kind: InsideKind, _ changed: Date, _ text: String, _ query: InsideQuery) -> InsideHit? {
        var text = text
        guard let match = text.withUTF8({ Folding.fold($0).withUnsafeBufferPointer(query.match) }) else { return nil }
        let ending = (path as NSString).pathExtension.lowercased()
        // A page breaks its lines wherever it is full.
        var (line, page) = line(match.line, of: text, query, isBroken: ending == "pdf")
        // The signs of a list, a task or a heading say nothing here.
        if ["md", "markdown", "mdx"].contains(ending) { line.replace(/^\s*(?:#{1,6}|>|(?:[-*+]|\d{1,3}[.)])(?:\s+\[[ xX]\])?)\s+/, with: "", maxReplacements: 1) }
        let (short, marks) = shortened(line, query)
        return InsideHit(path: path, kind: kind, changed: changed, count: match.count, line: match.line + 1, page: ending == "pdf" ? page : nil, text: short, marks: marks, isTogether: match.isTogether, isWord: match.isWord)
    }

    /// With `isBroken`, the lines before and after it too.
    private static func line(_ number: Int, of text: String, _ query: InsideQuery, isBroken: Bool) -> (String, page: Int) {
        var text = text
        return text.withUTF8 { bytes in
            var (start, left, page) = (0, number, 1)
            while left > 0, start < bytes.count {
                if bytes[start] == 0x0A { left -= 1 }
                if bytes[start] == 0x0C { page += 1 }
                start += 1
            }
            if start < bytes.count, bytes[start] == 0x0C { page += 1 }
            var end = bytes[start...].firstIndex(of: 0x0A) ?? bytes.count
            if isBroken {
                // Not beyond this page.
                if start > 1, bytes[start] != 0x0C { start = (bytes[..<(start - 1)].lastIndex { $0 == 0x0A } ?? -1) + 1 }
                if end + 1 < bytes.count, bytes[end + 1] != 0x0C { end = bytes[(end + 1)...].firstIndex(of: 0x0A) ?? bytes.count }
            }
            return (String(decoding: near(query, UnsafeBufferPointer(rebasing: bytes[start..<end])), as: UTF8.self), page)
        }
    }

    /// The part of a line around what was found. Some files are one line of millions of letters.
    private static func near(_ query: InsideQuery, _ line: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8> {
        let size = 4096
        guard line.count > size else { return line }
        func cut(_ at: Int) -> Int {
            var at = min(max(at, 0), line.count)
            while at > 0, at < line.count, line[at] & 0xC0 == 0x80 { at -= 1 }
            return at
        }
        for term in [query.whole].compactMap(\.self) + query.terms {
            var start = 0
            while start < line.count {
                // Each part begins in the one before, for what lies on the border.
                let part = UnsafeBufferPointer(rebasing: line[cut(start - 512)..<cut(start + size)])
                if Folding.fold(part).withUnsafeBufferPointer({ InsideQuery.find(term, in: $0, from: 0) }) != nil {
                    return UnsafeBufferPointer(rebasing: line[cut(start - 1024)..<cut(start + size)])
                }
                start += size
            }
        }
        return UnsafeBufferPointer(rebasing: line[0..<cut(size)])
    }

    /// Starts shortly before what was found: a row has room for some forty letters.
    static func shortened(_ line: String, _ query: InsideQuery) -> (String, [NSRange]) {
        var text = line.replacing(/[\s\u{0C}]+/, with: " ").trimmingCharacters(in: .whitespaces)
        if let first = query.places(in: text, limit: 1).first, first.location > 18 {
            let whole = text as NSString
            var start = first.location - 16
            // At the start of a word.
            let space = whole.range(of: " ", range: NSRange(location: start, length: 16))
            if space.length > 0 { start = space.location + 1 }
            text = "\u{2026}" + whole.substring(from: whole.rangeOfComposedCharacterSequence(at: start).location)
        }
        if text.utf16.count > 160 { text = String(text.prefix(160)) }
        return (text, query.places(in: text, limit: 20))
    }
}
