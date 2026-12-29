import FileIndex
import Foundation
import Inside
import WhippetCore

/// Everything needed to look inside files away from the main thread.
struct InsideJob: Sendable {
    /// More files than this in a folder take too long to read while someone waits.
    private static let mostRead = 3000

    var home: String
    /// Nil is everywhere.
    var folder: String?
    var store: InsideStore?
    var rules: InsideRules
    var names: IndexRules
    var kind: KindFilter?
    /// How long it goes on looking for more once there is something to show.
    var patience = Duration.milliseconds(80)
    /// Of each kind.
    var limit = ListBuilder.limit
    var outdated = Flag()

    func find(_ query: InsideQuery, _ typed: SearchFilter?) -> InsideFound {
        let filter = kind?.filter(with: typed) ?? typed
        if filter?.isFolder == true { return InsideFound() }
        let isOutdated: @Sendable () -> Bool = { [outdated] in outdated.withLock { $0 } }
        return withDownloads(allowed: false) {
            guard let folder else { return store.map { InsideSearch.everywhere(query, in: $0, limit: limit, filter: filter, patience: patience, isOutdated: isOutdated) } ?? InsideFound() }
            let endings = InsideKind.textEndings.union(InsideKind.packed).union(InsideKind.pictures)
            let (files, isCut) = FolderFiles.list(folder, endings: endings, rules: names, limit: Self.mostRead, omits: rules.omits, isOutdated: isOutdated)
            // The index has them all, unless this is a folder that is left out of it.
            if isCut, let store, store.isComplete, names.covers(folder), !rules.leavesOut(folder) { return InsideSearch.everywhere(query, in: store, under: folder, limit: limit, filter: filter, patience: patience, isOutdated: isOutdated) }
            var found = InsideSearch.on(files, query, store: store, rules: rules, limit: limit, filter: filter, isOutdated: isOutdated)
            if isCut { found.isMore = true }
            return found
        }
    }

    /// For the list that shows nothing else.
    func answer(_ text: String, _ query: InsideQuery, progress: InsideProgress, showsSoFar: Bool) -> InsideAnswer {
        let typed = InsideTyped(text)
        var answer = InsideAnswer(query: text, found: find(query, typed.filter), folder: folder, progress: progress)
        (answer.kind, answer.isFiltered, answer.showsSoFar) = (kind, typed.filter != nil, showsSoFar)
        guard answer.found.hits.isEmpty, folder != nil || progress == .ready else { return answer }
        for fewer in InsideTyped.fewer(than: text) where !outdated.withLock({ $0 }) {
            let typed = InsideTyped(fewer)
            guard let query = InsideQuery(typed.words) else { continue }
            let found = find(query, typed.filter)
            if !found.hits.isEmpty {
                answer.fewer = (fewer, found.hits.count, found.isMore)
                break
            }
        }
        return answer
    }
}
