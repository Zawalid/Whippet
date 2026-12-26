import CoreGraphics
import FileIndex
import Foundation
import PDFKit
import Synchronization

/// PDFs, from pictures and from other PDFs.
extension Making {
    /// What the page for joining says of one PDF.
    public enum Pages: Equatable, Sendable {
        case count(Int)
        /// Why it cannot be joined, in a word or two, and in full.
        case none(String, Problem)
    }

    public static func pages(_ path: String) -> Pages {
        withDownloads(allowed: false) {
            do throws(Problem) { return .count(try document(path).pageCount) } catch {
                return switch error {
                case .cloudOnly: .none("In the cloud", error)
                case locked: .none("Password", error)
                case .gone: .none("Gone", error)
                default: .none("Cannot be read", error)
                }
            }
        }
    }

    private static let locked = Problem.other("it has a password")

    private static func document(_ path: String) throws(Problem) -> PDFDocument {
        guard let facts = ItemFacts.read(path) else { throw .gone }
        if facts.isCloudOnly { throw .cloudOnly }
        guard access(path, R_OK) == 0 else { throw FileWork.problem(errno, path) }
        guard let document = PDFDocument(url: URL(filePath: path)), document.isLocked || document.pageCount > 0 else { throw .other("it is damaged, or not a PDF") }
        // Some open without one, and still do not let their pages go elsewhere.
        if document.isLocked || document.isEncrypted && !document.allowsDocumentAssembly && !document.allowsCopying { throw locked }
        return document
    }

    static func join(_ paths: [String], _ isStopped: @Sendable () -> Bool) -> Result {
        var result = Result()
        var documents: [PDFDocument] = []
        for path in paths {
            do throws(Problem) { documents.append(try document(path)) } catch { result.refused.append((path, error)) }
        }
        guard documents.count > 1 else {
            // One alone would only be copied.
            if result.refused.isEmpty, let path = paths.first { result.refused.append((path, .other("there is nothing to join it to"))) }
            return result
        }
        let all = documents.reduce(0) { $0 + $1.pageCount }
        let joined = PDFDocument()
        write(&result, by: paths[0], as: "Joined", pages: all, isStopped) { held throws(Problem) in
            for document in documents {
                for index in 0..<document.pageCount {
                    if isStopped() { throw .stopped }
                    try autoreleasepool { () -> Swift.Result<Void, Problem> in
                        // A copy: the page itself belongs to the document it came from.
                        guard let page = document.page(at: index)?.copy() as? PDFPage else { return .failure(.other("one of its pages is damaged")) }
                        joined.insert(page, at: joined.pageCount)
                        return .success(())
                    }.get()
                }
            }
            // Written here, since macOS says it went well on a full disk too.
            guard let data = try packed(joined, isStopped) else { throw .other("macOS could not write the PDF") }
            try FileWork.write(data, held)
        }
        result.sources = documents.count
        return result
    }

    /// Nearly all the time goes into this, and macOS neither says how far it is nor stops. So it is left to finish by
    /// itself when it is no longer wanted.
    private static func packed(_ document: PDFDocument, _ isStopped: () -> Bool) throws(Problem) -> Data? {
        nonisolated(unsafe) let document = document
        let (made, isDone) = (Packed(), DispatchSemaphore(value: 0))
        DispatchQueue.global(qos: .userInitiated).async {
            withDownloads(allowed: false) {
                let data = document.dataRepresentation()
                made.data.withLock { $0 = data }
            }
            isDone.signal()
        }
        while isDone.wait(timeout: .now() + 0.05) == .timedOut { if isStopped() { throw .stopped } }
        return made.data.withLock { $0 }
    }

    /// One PDF with a page for each picture.
    static func bind(_ paths: [String], _ progress: @escaping @Sendable (Int64, Int64) -> Void, _ isStopped: @escaping @Sendable () -> Bool) -> Result {
        typealias Sheet = (data: Data, size: CGSize)
        var result = Result()
        guard let first = paths.first else { return result }
        var (count, refused): (Int, [(String, Problem)]) = (0, [])
        progress(0, Int64(paths.count))
        let name = paths.count == 1 ? place(first, ending: "pdf").stem : "Pictures"
        write(&result, by: first, as: name, pages: nil, isStopped) { held throws(Problem) in
            let file = try PDFFile(held)
            guard let context = CGContext(consumer: file.consumer, mediaBox: nil, [kCGPDFContextCreator: "Pathbar"] as CFDictionary) else { throw .other("macOS could not write the PDF") }
            // A few at a time, since each is held whole until its page is written.
            for start in stride(from: 0, to: paths.count, by: 8) {
                if isStopped() || file.reason != 0 {
                    context.closePDF()
                    if isStopped() { throw .stopped }
                    try file.close()
                }
                let part = Array(paths[start..<min(start + 8, paths.count)])
                let sheets = inParallel(part) { path -> Swift.Result<[Sheet], Problem> in
                    do throws(Problem) {
                        var sheets: [Sheet] = []
                        try Picture(path).pages { data, size in sheets.append((data, size)) }
                        return .success(sheets)
                    } catch { return .failure(error) }
                }
                for (path, sheets) in Swift.zip(part, sheets) {
                    switch sheets {
                    case .failure(let problem): refused.append((path, problem))
                    case .success(let sheets):
                        for sheet in sheets {
                            // Goes in as it is, without being packed a second time.
                            guard let provider = CGDataProvider(data: sheet.data as CFData), let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { continue }
                            var box = CGRect(origin: .zero, size: sheet.size)
                            context.beginPage(mediaBox: &box)
                            context.draw(image, in: box)
                            context.endPage()
                            count += 1
                        }
                    }
                }
                progress(Int64(min(start + 8, paths.count)), Int64(paths.count))
            }
            context.closePDF()
            if count == 0 { throw .other("there was no picture to put in it") }
            try file.close()
        }
        if result.made.isEmpty, !refused.isEmpty { result.refused = [] }
        result.refused = refused + result.refused
        (result.count, result.sources) = (count, paths.count - refused.count)
        return result
    }

    private static func write(_ result: inout Result, by path: String, as name: String, pages: Int?, _ isStopped: () -> Bool, _ work: (_ held: String) throws(Problem) -> Void) {
        let folder = PathForms.parent(path) ?? "/"
        let held = FileWork.held(in: folder)
        do throws(Problem) {
            try work(held)
            if isStopped() { throw .stopped }
            result.made = [try FileWork.keep(held, in: folder, as: name, ending: "pdf")]
            result.count = pages ?? 0
            result.bytes = ItemFacts.read(result.made[0].path)?.size ?? 0
        } catch {
            unlink(held)
            result.refused.append((path, error))
        }
    }
}

private final class Packed: Sendable { let data = Mutex(Data?.none) }

/// Takes what macOS writes of a PDF. macOS itself does not say when some of it did not fit on the disk.
private final class PDFFile {
    private let path: String
    private var file: Int32
    /// What went wrong first, as an `errno`.
    private(set) var reason: Int32 = 0

    init(_ path: String) throws(FileWork.Problem) {
        (self.path, file) = (path, try FileWork.create(path))
    }

    deinit { if file >= 0 { Darwin.close(file) } }

    /// Used only while this is there.
    var consumer: CGDataConsumer {
        var calls = CGDataConsumerCallbacks(
            putBytes: { me, bytes, count in
                let me = Unmanaged<PDFFile>.fromOpaque(me!).takeUnretainedValue()
                if me.reason == 0 { me.reason = FileWork.write(UnsafeRawBufferPointer(start: bytes, count: count), to: me.file) }
                // It would go on without a word, so it is asked afterwards.
                return count
            }, releaseConsumer: nil)
        return CGDataConsumer(info: Unmanaged.passUnretained(self).toOpaque(), cbks: &calls)!
    }

    /// Fails when not all of it was written.
    func close() throws(FileWork.Problem) {
        if Darwin.close(file) != 0, reason == 0 { reason = errno }
        file = -1
        if reason != 0 { throw FileWork.problem(reason, path) }
    }
}
