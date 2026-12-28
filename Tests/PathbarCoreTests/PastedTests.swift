import FileIndex
import Foundation
import ImageIO
import Testing
@testable import PathbarCore

struct PastedTests {
    private let zone = TimeZone(identifier: "UTC")!
    private let date = Date(timeIntervalSince1970: 1_798_466_580)  // 2026-12-28 14:03 UTC

    private func file(_ text: String) throws -> Pasted.File { try Pasted.file(.text(text), at: date, timeZone: zone) }
    private func words(_ text: String) -> Pasted.Failure? {
        do throws(Pasted.Failure) { _ = try Pasted.file(.text(text), at: date, timeZone: zone) } catch { return error }
        return nil
    }

    @Test func textKeepsItsBytesAndIsNamedAfterItsFirstWords() throws {
        let made = try file("\n\n  Shopping for Friday  \nmilk\r\neggs\n")
        #expect(made.stem == "Shopping for Friday")
        #expect(made.ending == "txt")
        #expect(made.data == Data("\n\n  Shopping for Friday  \nmilk\r\neggs\n".utf8))
    }

    @Test(arguments: [
        ("قائمة التسوق ليوم الجمعة", "قائمة التسوق ليوم الجمعة"), ("Été à Fès, déjà reçu", "Été à Fès, déjà reçu"), ("\u{1F389} Party \u{1F469}\u{200D}\u{1F467}", "\u{1F389} Party \u{1F469}\u{200D}\u{1F467}"), ("\u{1F389}", "\u{1F389}"),
        ("a/b: c\\d\te", "a b c d e"), (".hidden file", "hidden file"), ("../../etc/passwd", "etc passwd"), ("Done. ", "Done"), ("ab\u{202E}cd\u{07}", "abcd"),
    ])
    func names(_ text: String, _ expected: String) throws {
        #expect(try file(text).stem == expected)
    }

    @Test func whatPathbarCopiedIsTold() {
        #expect(Pasted.offer(["public.utf8-plain-text", Pasted.ours], isLink: false) == Pasted.Offer(.text, hasWords: true, isOurs: true))
        #expect(Pasted.offer(["public.utf8-plain-text"], isLink: false)?.isOurs == false)
    }

    @Test func longFirstLinesAreCutBetweenWords() throws {
        let stem = try file(String(repeating: "several words in a line ", count: 5000)).stem
        #expect(stem.count <= 40)
        #expect(stem == "several words in a line several words in")
        #expect(try file(String(repeating: "x", count: 5000)).stem.count == 40)
        // Marks piled on letters take many bytes.
        #expect(try file(String(repeating: "e\u{301}\u{302}\u{303}\u{304}\u{305}\u{306}", count: 100)).stem.utf8.count <= 180)
    }

    @Test(arguments: ["///", "...", "--- ***", "::"])
    func textWithoutAnythingForANameIsNamedByTheTime(_ text: String) throws {
        #expect(try file(text).stem == "Text 2026-12-28 at 14.03")
    }

    @Test func nothingAndOnlySpacesMakeNothing() {
        #expect(words("") == .empty)
        #expect(words("  \n\t ") == .onlySpaces)
    }

    @Test func oneWebLinkBecomesAWebloc() throws {
        let made = try file("  https://www.example.com/docs/guide?page=2 \n")
        #expect(made.ending == "webloc")
        #expect(made.stem == "example.com guide")
        let list = try PropertyListSerialization.propertyList(from: made.data, format: nil) as? [String: String]
        #expect(list == ["URL": "https://www.example.com/docs/guide?page=2"])
        #expect(try file("http://example.com").stem == "example.com")
    }

    @Test(arguments: ["see https://example.com", "https://example.com and more", "https://a.com\nhttps://b.com", "example.com", "file:///etc/hosts", "mailto:a@b.com", "https://"])
    func anythingElseStaysText(_ text: String) throws {
        #expect(try file(text).ending == "txt")
    }

    @Test func wholeObjectsAndListsBecomeJSON() throws {
        let made = try file("{\n  \"name\": \"Pathbar\", \"tags\": [1]\n}\n")
        #expect(made.ending == "json")
        #expect(made.stem == "name Pathbar tags 1")
        #expect(try file(" [1, 2, 3] ").ending == "json")
        #expect(try file("[]").stem == "Text 2026-12-28 at 14.03")
    }

    @Test(arguments: ["{\"name\": }", "{name: 1}", "[1, 2", "{} and then some", "12", "\"a string\"", "[x] to do"])
    func brokenJSONStaysText(_ text: String) throws {
        #expect(try file(text).ending == "txt")
    }

    @Test func picturesKeepTheirKindAndTIFFBecomesPNG() throws {
        for (type, ending) in [("public.png", "png"), ("public.jpeg", "jpg"), ("public.heic", "heic"), ("com.compuserve.gif", "gif"), ("com.adobe.pdf", "pdf")] {
            let made = try Pasted.file(.picture(Data([1, 2, 3]), type: type), at: date, timeZone: zone)
            #expect(made == Pasted.File(data: Data([1, 2, 3]), stem: "Picture 2026-12-28 at 14.03", ending: ending))
        }
        let context = CGContext(data: nil, width: 6, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let tiff = NSMutableData()
        let destination = CGImageDestinationCreateWithData(tiff, "public.tiff" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(destination))
        let made = try Pasted.file(.picture(tiff as Data, type: "public.tiff"), at: date, timeZone: zone)
        #expect(made.ending == "png")
        #expect(made.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func moreThanTheLimitIsRefused() {
        #expect(throws: Pasted.Failure.tooLarge) { try Pasted.file(.text("12345"), at: date, limit: 4) }
        #expect(throws: Pasted.Failure.tooLarge) { try Pasted.file(.picture(Data(count: 5), type: "public.png"), at: date, limit: 4) }
        #expect(Pasted.Failure.tooLarge.words.contains("200 MB"))
    }

    @Test func theKindsSayWhatThereIs() {
        let text = "public.utf8-plain-text"
        #expect(Pasted.offer([], isLink: false) == nil)
        #expect(Pasted.offer([text], isLink: false) == Pasted.Offer(.text, hasWords: true))
        #expect(Pasted.offer([text], isLink: true)?.kind == .link)
        #expect(Pasted.offer(["public.url", text], isLink: false)?.kind == .link)
        #expect(Pasted.offer(["public.png"], isLink: false) == Pasted.Offer(.picture, hasWords: false))
        #expect(Pasted.offer(["public.tiff", text], isLink: false) == Pasted.Offer(.picture, hasWords: true))
        // Cells of a table, with a picture of themselves.
        #expect(Pasted.offer(["public.rtf", "com.adobe.pdf", text], isLink: false)?.kind == .text)
        #expect(Pasted.offer(["public.file-url", "public.tiff", text], isLink: false)?.kind == .files)
        for mark in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"] {
            #expect(Pasted.offer([mark, text], isLink: false) == nil)
            #expect(Pasted.offer([mark, "public.png"], isLink: false) == nil)
        }
        #expect(Pasted.pictureType(["public.tiff", "public.jpeg", "public.png"]) == "public.jpeg")
        #expect(Pasted.pictureType(["public.tiff"]) == "public.tiff")
    }

    @Test func nothingIsWrittenOverAndFailuresLeaveNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pasted-\(UUID().uuidString)").path(percentEncoded: false)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let first = try Pasted.make(.text("Notes"), in: folder, at: date)
        let second = try Pasted.make(.text("Notes"), in: folder, at: date)
        #expect((first.file.path as NSString).lastPathComponent == "Notes.txt")
        #expect((second.file.path as NSString).lastPathComponent == "Notes 2.txt")
        #expect(throws: Pasted.Failure.disk(.stopped)) { try Pasted.make(.text("Other"), in: folder, at: date, isStopped: { true }) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        #expect(throws: Pasted.Failure.disk(.notAllowed)) { try Pasted.make(.text("Other"), in: folder, at: date) }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).sorted() == ["Notes 2.txt", "Notes.txt"])
        #expect(throws: Pasted.Failure.disk(.folderGone)) { try Pasted.make(.text("Other"), in: folder + "/not there", at: date) }
        #expect(Pasted.Failure.disk(.full).words == "The disk is full. Nothing was made.")
    }

    @Test func theActionsOfferItWhenToldWhatWasCopied() {
        let folder = LauncherRow(path: "/a", name: "a", isFolder: true)
        let actions = ItemAction.available(for: folder, commands: [], isPinned: false, canChange: true, copied: .picture)
        #expect(actions.map(\.title).contains("Paste picture as a file"))
        #expect(!ItemAction.available(for: folder, commands: [], isPinned: false, canChange: true, copied: .files).contains(.paste(.files)))
        let file = LauncherRow(path: "/a.txt", name: "a.txt", isFolder: false)
        #expect(ItemAction.available(for: file, commands: [], isPinned: false, canChange: true, copied: .text).contains(.paste(.text)))
        #expect(!ItemAction.available(for: file, commands: [], isPinned: false, canChange: true).contains(.paste(.text)))
    }
}
