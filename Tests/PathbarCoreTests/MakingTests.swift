import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Synchronization
import Testing
import UniformTypeIdentifiers

@testable import PathbarCore

/// A folder of made-up files, gone with the test.
private final class Desk: Sendable {
    let root: String

    init() {
        let path = NSTemporaryDirectory() + "pathbar-making-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        root = realpath(path, nil).map { String(cString: $0) }!
    }

    deinit {
        for item in (try? FileManager.default.subpathsOfDirectory(atPath: root)) ?? [] { chmod(root + "/" + item, 0o700) }
        chmod(root, 0o700)
        try? FileManager.default.removeItem(atPath: root)
    }

    subscript(_ name: String) -> String { root + "/" + name }
    var all: [String] { try! FileManager.default.subpathsOfDirectory(atPath: root).sorted() }

    func put(_ name: String, _ text: String = "x") {
        try! FileManager.default.createDirectory(atPath: (self[name] as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: URL(filePath: self[name]))
    }

    func text(_ name: String) -> String? { try? String(contentsOfFile: self[name], encoding: .utf8) }

    /// Red at the top left, blue elsewhere, with some noise so that it weighs something.
    func picture(_ name: String, _ width: Int, _ height: Int, _ type: UTType, noise: Bool = false, hole: Bool = false, alpha: Bool = false, _ facts: [CFString: Any] = [:]) {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let info = hole || alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: height / 2, width: width / 2, height: height - height / 2))
        if noise {
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            var seed = UInt32(name.utf8.reduce(7) { $0 + Int($1) })
            for index in 0..<(width * height * 4) where index % 4 != 3 {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                bytes[index] = UInt8(truncatingIfNeeded: (Int(bytes[index]) + Int(seed >> 27)) / 2)
            }
        }
        if hole { context.clear(CGRect(x: 0, y: 0, width: width / 4, height: height / 4)) }
        let target = CGImageDestinationCreateWithURL(URL(filePath: self[name]) as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(target, context.makeImage()!, facts as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
    }

    func facts(_ name: String) -> [CFString: Any] {
        CGImageSourceCreateWithURL(URL(filePath: self[name]) as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any] ?? [:]
    }

    func size(_ name: String) -> [Int] { [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight].map { facts(name)[$0] as? Int ?? 0 } }

    /// Red, green, blue and how see-through, near a corner.
    func color(_ name: String, right: Bool = false, bottom: Bool = false) -> [Int] {
        let source = CGImageSourceCreateWithURL(URL(filePath: self[name]) as CFURL, nil)!, image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let (x, y) = (right ? image.width - 3 : 2, bottom ? 2 : image.height - 3)
        context.draw(image, in: CGRect(x: -x, y: -y, width: image.width, height: image.height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<4).map { Int(bytes[$0]) }
    }

    func pdf(_ name: String, pages: Int, width: CGFloat = 200, password: String? = nil) {
        var box = CGRect(x: 0, y: 0, width: width, height: 100)
        let info = password.map { [kCGPDFContextUserPassword: $0, kCGPDFContextOwnerPassword: $0] as CFDictionary }
        let context = CGContext(URL(filePath: self[name]) as CFURL, mediaBox: &box, info)!
        for _ in 0..<pages {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
    }

    func make(_ make: Make, _ names: String..., stop: Bool = false) -> Making.Result {
        Making.run(make, names.map { self[$0] }, progress: { _, _ in }, isStopped: { stop })
    }
}

private func names(_ result: Making.Result) -> [String] { result.made.map { ($0.path as NSString).lastPathComponent } }
private func reason(_ result: Making.Result) -> String { result.reason ?? "" }

@Suite struct MakingPictures {
    @Test func smallerForAMessage() {
        let desk = Desk()
        desk.picture("a.png", 2400, 1200, .png, noise: true, alpha: true)
        let before = try! Data(contentsOf: URL(filePath: desk["a.png"]))
        let result = desk.make(.smaller(.message), "a.png")
        #expect(names(result) == ["a small.jpg"] && desk.size("a small.jpg") == [1600, 800] && result.before == before.count && result.bytes < result.before)
        #expect(try! Data(contentsOf: URL(filePath: desk["a.png"])) == before && desk.all == ["a small.jpg", "a.png"])
        // A second time it gets another name.
        #expect(names(desk.make(.smaller(.message), "a.png")) == ["a small 2.jpg"])
        #expect(result.words(.smaller(.message))?.title == "Made a small.jpg")
    }

    @Test func halfKeepsTheKind() {
        let desk = Desk()
        desk.picture("a.png", 401, 200, .png, noise: true)
        desk.picture("b.jpeg", 400, 200, .jpeg, noise: true)
        desk.picture("c.heic", 400, 200, .heic, noise: true)
        desk.picture("d.tiff", 400, 200, .tiff, noise: true)
        let result = desk.make(.smaller(.half), "a.png", "b.jpeg", "c.heic", "d.tiff")
        #expect(names(result) == ["a small.png", "b small.jpeg", "c small.heic", "d small.jpg"] && result.refused.isEmpty)
        #expect(desk.size("b small.jpeg") == [200, 100] && desk.size("c small.heic") == [200, 100] && desk.size("a small.png")[0] == 201)
        #expect(result.words(.smaller(.half))?.title == "4 smaller pictures")
    }

    @Test(arguments: [("a.png", UTType.png), ("a.jpg", .jpeg)]) func underAMegabyte(name: String, type: UTType) {
        let desk = Desk()
        desk.picture(name, 2000, 1500, type, noise: true, [kCGImageDestinationLossyCompressionQuality: 1])
        #expect(ItemFacts.read(desk[name])!.size > 1_000_000)
        let result = desk.make(.smaller(.megabyte), name)
        #expect(result.made.count == 1 && result.bytes <= 1_000_000 && result.bytes > 500_000, "\(result.bytes) \(reason(result))")
        desk.picture("tiny.png", 40, 40, .png)
        #expect(reason(desk.make(.smaller(.megabyte), "tiny.png")).contains("that small already"))
        #expect(desk.make(.smaller(.message), "tiny.png").made.isEmpty)
    }

    /// Four flat colours in thin lines, which halving blurs into many.
    @Test func neverMakesOneHeavier() {
        let desk = Desk()
        let context = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 4800, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        var seed: UInt32 = 3
        for index in 0..<(1200 * 800) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let level = seed >> 28 == 0 ? UInt8(255) : 0
            for part in 0..<3 { bytes[index * 4 + part] = level }
        }
        let target = CGImageDestinationCreateWithURL(URL(filePath: desk["a.png"]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(target, context.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(target))
        let result = desk.make(.smaller(.half), "a.png")
        #expect(result.made.isEmpty || result.bytes < result.before, "\(result.bytes) \(result.before)")
    }

    @Test func turnedPhotosStandUp() {
        let desk = Desk()
        // Held on its side: what is at the left of the file is at the top.
        desk.picture("a.jpg", 400, 200, .jpeg, [kCGImagePropertyOrientation: 6])
        #expect(names(desk.make(.convert(.png), "a.jpg")) == ["a.png"] && desk.size("a.png") == [200, 400])
        #expect(desk.facts("a.png")[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
        let (first, last) = (desk.color("a.png", right: true), desk.color("a.png", bottom: true))
        #expect(first[0] > 200 && first[2] < 60 && last[0] < 60 && last[2] > 200)
        #expect(desk.make(.smaller(.half), "a.jpg").made.count == 1 && desk.size("a small.jpg") == [100, 200])
    }

    @Test func keepsTheDateAndNotThePlace() {
        let desk = Desk()
        desk.picture("a.jpg", 400, 200, .jpeg, [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:05:01 10:00:00"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 38.7, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 9.1, kCGImagePropertyGPSLongitudeRef: "W"],
        ])
        #expect(desk.facts("a.jpg")[kCGImagePropertyGPSDictionary] != nil && Making.look([desk["a.jpg"]]).hasPlace)
        for (make, name) in [(Make.convert(.heic), "a.heic"), (.convert(.png), "a.png"), (.smaller(.half), "a small.jpg")] {
            #expect(desk.make(make, "a.jpg").made.count == 1)
            #expect(desk.facts(name)[kCGImagePropertyGPSDictionary] == nil)
            #expect((desk.facts(name)[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:05:01 10:00:00", "\(name)")
            #expect((desk.facts(name)[kCGImagePropertyProfileName] as? String)?.contains("P3") == true, "\(name)")
        }
    }

    @Test func seeThroughPartsStay() {
        let desk = Desk()
        desk.picture("a.png", 2400, 1200, .png, noise: true, hole: true)
        #expect(names(desk.make(.smaller(.message), "a.png")) == ["a small.png"] && desk.color("a small.png", bottom: true)[3] == 0)
        #expect(names(desk.make(.convert(.jpeg), "a.png")) == ["a.jpg"] && desk.color("a.jpg", bottom: true).allSatisfy { $0 > 240 })
    }

    @Test func refusesWhatCannotBe() throws {
        let desk = Desk()
        desk.put("text.png", "not a picture")
        desk.picture("good.png", 400, 200, .png, noise: true)
        desk.picture("whole.jpg", 1000, 800, .jpeg, noise: true)
        try Data(contentsOf: URL(filePath: desk["whole.jpg"])).prefix(30_000).write(to: URL(filePath: desk["cut.jpg"]))
        try Data(contentsOf: URL(filePath: desk["good.png"])).prefix(3000).write(to: URL(filePath: desk["cut.png"]))
        desk.picture("whole.heic", 1000, 800, .heic, noise: true)
        try Data(contentsOf: URL(filePath: desk["whole.heic"])).prefix(9000).write(to: URL(filePath: desk["cut.heic"]))
        // Whole, but without the mark at its end.
        try Data(contentsOf: URL(filePath: desk["whole.jpg"])).dropLast(2).write(to: URL(filePath: desk["open.jpg"]))
        #expect(!CutPicture.isCut(desk["open.jpg"], .jpeg) && CutPicture.isCut(desk["cut.jpg"], .jpeg))
        #expect(CutPicture.isCut(desk["cut.heic"], .heic) && !CutPicture.isCut(desk["whole.heic"], .heic) && !CutPicture.isCut(desk["whole.jpg"], .jpeg) && !CutPicture.isCut(desk["good.png"], .png))
        for make in [Make.convert(.heic), .smaller(.half)] {
            let result = desk.make(make, "text.png", "cut.jpg", "cut.png", "gone.png", "good.png")
            #expect(result.made.count == 1 && result.refused.count == 4, "\(result.refused)")
        }
        #expect(reason(desk.make(.convert(.png), "good.png")).contains("already is a PNG"))
        #expect(desk.make(.convert(.jpeg), "good.png", stop: true).made.isEmpty && reason(desk.make(.convert(.jpeg), "good.png", stop: true)) == "Stopped.")
        chmod(desk.root, 0o500)
        #expect(reason(desk.make(.convert(.jpeg), "good.png")).contains("does not allow"))
        chmod(desk.root, 0o700)
        #expect(!desk.all.contains { $0.contains(".pathbar") })
    }

    @Test func aMovingPictureIsNotStopped() {
        let desk = Desk()
        desk.picture("one.png", 60, 60, .png)
        let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: desk["one.png"]) as CFURL, nil)!, 0, nil)!
        for (name, type) in [("a.png", UTType.png), ("a.tiff", .tiff)] {
            let target = CGImageDestinationCreateWithURL(URL(filePath: desk[name]) as CFURL, type.identifier as CFString, 3, nil)!
            for _ in 0..<3 { CGImageDestinationAddImage(target, image, nil) }
            #expect(CGImageDestinationFinalize(target))
            #expect(desk.make(.smaller(.half), name).made.isEmpty)
        }
        // Each page of the other one is kept.
        #expect(desk.make(.convert(.pdf), "a.tiff").count == 3 && desk.make(.convert(.jpeg), "a.tiff").made.isEmpty)
    }

    @Test func weighsAsItMakes() throws {
        let desk = Desk()
        desk.picture("a.png", 2400, 1200, .png, noise: true)
        desk.picture("b.png", 2400, 1200, .png, noise: true)
        let paths = ["a.png", "b.png"].map { desk[$0] }
        let look = Making.look(paths)
        for make in Make.sizes + Make.formats(for: paths) {
            let known = Making.weigh(make, paths, isStopped: { false })
            let weight = try #require(known)
            let made = desk.make(make, "a.png", "b.png")
            #expect(abs((weight.bytes ?? 0) - made.bytes) < 5000, "\(make) \(weight) \(made.bytes) \(reason(made))")
        }
        let message = Make.smaller(.message)
        let known = Making.weigh(message, paths, isStopped: { false })
        #expect(message.line(look, nil, count: 2) == "1600 \u{D7} 800, JPEG" && message.line(look, known, count: 2) == "1600 \u{D7} 800, JPEG")
        #expect(Make.smaller(.half).line(look, nil, count: 2) == "1200 \u{D7} 600, PNG" && Make.smaller(.megabyte).line(look, nil, count: 2) == "As large as fits, PNG" && Make.convert(.pdf).line(look, nil, count: 2) == "2 pages")
        let stopped = Making.weigh(message, paths, isStopped: { true })
        desk.picture("tiny.png", 40, 40, .png)
        let small = Making.weigh(message, [desk["tiny.png"]], isStopped: { false })
        #expect(stopped == nil && small?.words == "Already small")
        // Of many, some are made and the rest worked out.
        let many = Making.weigh(message, Array(repeating: paths[0], count: 100), isStopped: { false })
        #expect(many?.isAbout == true && many!.words.hasPrefix("about "))
    }
}

@Suite struct MakingPDFs {
    @Test func joinsInOrder() {
        let desk = Desk()
        desk.pdf("a.pdf", pages: 2, width: 200)
        desk.pdf("b.pdf", pages: 1, width: 300)
        #expect(Making.pages(desk["a.pdf"]) == .count(2))
        let result = desk.make(.join, "b.pdf", "a.pdf")
        let made = PDFDocument(url: URL(filePath: desk["Joined.pdf"]))
        #expect(names(result) == ["Joined.pdf"] && result.count == 3 && (0..<3).map { made?.page(at: $0)?.bounds(for: .mediaBox).width } == [300, 200, 200])
        #expect(result.words(.join)?.title == "Joined 2 PDFs" && result.words(.join)?.detail.hasPrefix("3 pages, ") == true)
        #expect(names(desk.make(.join, "b.pdf", "a.pdf")) == ["Joined 2.pdf"])
    }

    @Test func leavesOutWhatIsLocked() {
        let desk = Desk()
        desk.pdf("a.pdf", pages: 2)
        desk.pdf("b.pdf", pages: 1)
        desk.pdf("locked.pdf", pages: 1, password: "secret")
        desk.put("text.pdf", "no")
        guard case .none("Password", _) = Making.pages(desk["locked.pdf"]), case .none("Cannot be read", _) = Making.pages(desk["text.pdf"]) else {
            Issue.record("\(Making.pages(desk["locked.pdf"])) \(Making.pages(desk["text.pdf"]))")
            return
        }
        let result = desk.make(.join, "a.pdf", "locked.pdf", "b.pdf")
        #expect(result.count == 3 && reason(result) == "locked.pdf could not be done: it has a password.")
        let none = desk.make(.join, "a.pdf", "locked.pdf")
        #expect(none.made.isEmpty && desk.make(.join, "a.pdf", "b.pdf", stop: true).made.isEmpty)
        #expect(!desk.all.contains { $0.contains(".pathbar") } && !desk.all.contains("Joined 2.pdf"))
    }

    @Test func onePageForEachPicture() {
        let desk = Desk()
        desk.picture("a.png", 1000, 500, .png)
        desk.picture("b.jpg", 200, 400, .jpeg, [kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144])
        desk.put("c.png", "no picture")
        let result = desk.make(.convert(.pdf), "a.png", "c.png", "b.jpg")
        let made = PDFDocument(url: URL(filePath: desk["Pictures.pdf"]))
        #expect(names(result) == ["Pictures.pdf"] && result.count == 2 && result.refused.count == 1)
        #expect(made?.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 842, height: 421) && made?.page(at: 1)?.bounds(for: .mediaBox).size == CGSize(width: 100, height: 200))
        #expect(names(desk.make(.convert(.pdf), "a.png")) == ["a.pdf"])
        let none = desk.make(.convert(.pdf), "c.png")
        #expect(none.made.isEmpty && none.refused.count == 1 && desk.all.filter { $0.contains(".pathbar") }.isEmpty)
    }
}

@Suite struct Zipping {
    @Test func thereAndBack() throws {
        let desk = Desk()
        desk.put("Émile/a.txt", "one")
        desk.put("Émile/sub/b.txt", "two")
        desk.put("Émile/.DS_Store")
        symlink("a.txt", desk["Émile/link"])
        link(desk["Émile/a.txt"], desk["Émile/same.txt"])
        chmod(desk["Émile/a.txt"], 0o755)
        let result = desk.make(.zip, "Émile")
        #expect(names(result) == ["Émile.zip"], "\(reason(result))")
        let list = try #require(Archive.list(desk["Émile.zip"], patience: 5))
        #expect(list.items.map(\.name) == ["Émile", "sub", "a.txt", "link", "same.txt"] && list.items.map(\.isInside) == [false, true, true, true, true] && list.files == 4 && !list.isCut)
        // The folder in it has the same name, so it comes out by itself.
        let back = desk.make(.unzip, "Émile.zip")
        #expect(names(back) == ["Émile 2"] && desk.text("Émile 2/a.txt") == "one" && desk.text("Émile 2/sub/b.txt") == "two" && desk.text("Émile 2/same.txt") == "one" && back.count == 4)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: desk["Émile 2/link"])) == "a.txt" && access(desk["Émile 2/a.txt"], X_OK) == 0)
        #expect(!desk.all.contains { $0.contains(".pathbar") || $0 == "Émile 2/.DS_Store" })
    }

    @Test func severalWithOddNames() throws {
        let desk = Desk()
        for name in ["@odd.txt", "-x.txt", "one/a.txt", "two/A.txt", "a b\u{201C}.txt"] { desk.put(name, name) }
        let result = desk.make(.zip, "@odd.txt", "-x.txt", "one/a.txt", "two/A.txt", "a b\u{201C}.txt")
        #expect(names(result) == ["Archive.zip"], "\(reason(result))")
        #expect(names(desk.make(.unzip, "Archive.zip")) == ["Archive"])
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: desk["Archive"])) == ["@odd.txt", "-x.txt", "a.txt", "A 2.txt", "a b\u{201C}.txt"] && desk.text("Archive/A 2.txt") == "two/A.txt")
        // One file: its whole name stays in that of the ZIP file.
        #expect(names(desk.make(.zip, "-x.txt")) == ["-x.txt.zip"] && names(desk.make(.unzip, "-x.txt.zip")) == ["-x 2.txt"])
    }

    @Test func otherKinds() throws {
        let desk = Desk()
        desk.put("in/a.txt", "one")
        let run = Process()
        (run.executableURL, run.arguments) = (URL(filePath: "/usr/bin/tar"), ["-czf", desk["Pack.tar.gz"], "-C", desk.root, "in"])
        try run.run()
        run.waitUntilExit()
        #expect(names(desk.make(.unzip, "Pack.tar.gz")) == ["Pack"] && desk.text("Pack/in/a.txt") == "one" && Archive.list(desk["Pack.tar.gz"], patience: 5)?.files == 1)
    }

    /// Made by hand, since no good program makes them.
    private func craft(_ files: [(name: [UInt8], text: String)]) -> Data {
        var (all, list): (Data, Data) = (Data(), Data())
        func number(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }) }
        for (name, text) in files {
            let data = Data(text.utf8)
            var sum: UInt32 = .max
            for byte in data {
                sum ^= UInt32(byte)
                for _ in 0..<8 { sum = sum & 1 == 1 ? sum >> 1 ^ 0xEDB8_8320 : sum >> 1 }
            }
            let head = number(10, 2) + number(0, 2) + number(0, 2) + number(0, 4) + number(Int(~sum), 4) + number(data.count, 4) + number(data.count, 4) + number(name.count, 2) + number(0, 2)
            list += number(0x0201_4B50, 4) + number(10, 2) + head + number(0, 2) + number(0, 2) + number(0, 2) + number(0, 4) + number(all.count, 4) + Data(name)
            all += number(0x0403_4B50, 4) + head + Data(name) + data
        }
        return all + list + number(0x0605_4B50, 4) + number(0, 4) + number(files.count, 2) + number(files.count, 2) + number(list.count, 4) + number(all.count, 4) + number(0, 2)
    }

    @Test func neverWritesOutsideItsFolder() throws {
        let desk = Desk()
        desk.put("in/keep.txt", "mine")
        try craft([(Array("../keep.txt".utf8), "theirs"), (Array("ok.txt".utf8), "ok")]).write(to: URL(filePath: desk["in/Bad.zip"]))
        let result = desk.make(.unzip, "in/Bad.zip")
        #expect(result.made.isEmpty && reason(result).contains("outside its folder") && desk.text("in/keep.txt") == "mine" && desk.all == ["in", "in/Bad.zip", "in/keep.txt"])
    }

    @Test func namesOfOldWindowsPrograms() throws {
        let desk = Desk()
        try craft([(Array("caf".utf8) + [0x82] + Array(".txt".utf8), "x"), (Array("b.txt".utf8), "y")]).write(to: URL(filePath: desk["Old.zip"]))
        #expect(Archive.list(desk["Old.zip"], patience: 5)?.items.map(\.name) == ["b.txt", "café.txt"])
        #expect(names(desk.make(.unzip, "Old.zip")) == ["Old"] && desk.text("Old/café.txt") == "x")
    }

    @Test func refusesWhatIsDamagedOrLocked() throws {
        let desk = Desk()
        desk.put("a.txt", String(repeating: "abcdefgh", count: 5000))
        #expect(desk.make(.zip, "a.txt").made.count == 1)
        try Data(contentsOf: URL(filePath: desk["a.txt.zip"])).prefix(90).write(to: URL(filePath: desk["Cut.zip"]))
        desk.put("Text.zip", "no")
        let run = Process()
        (run.executableURL, run.arguments, run.currentDirectoryURL) = (URL(filePath: "/usr/bin/zip"), ["-q", "-P", "secret", "Locked.zip", "a.txt"], URL(filePath: desk.root))
        try run.run()
        run.waitUntilExit()
        let before = desk.all
        for (name, words) in [("Cut.zip", "damaged"), ("Text.zip", "damaged"), ("Locked.zip", "password")] {
            let result = desk.make(.unzip, name)
            #expect(result.made.isEmpty && reason(result).contains(words), "\(name) \(reason(result))")
        }
        #expect(desk.make(.zip, "gone.txt").made.isEmpty && desk.make(.zip, "a.txt", stop: true).made.isEmpty && desk.make(.unzip, "a.txt.zip", stop: true).made.isEmpty)
        #expect(desk.all == before)
        chmod(desk["a.txt"], 0)
        #expect(desk.make(.zip, "a.txt").made.isEmpty && desk.all == before)
    }

    @Test func aTakenNameLeavesAnAppAnApp() {
        let desk = Desk()
        desk.put("Foo.app/Contents/Info.plist")
        #expect(names(desk.make(.zip, "Foo.app")) == ["Foo.app.zip"] && names(desk.make(.unzip, "Foo.app.zip")) == ["Foo 2.app"])
    }

    @Test func losesNothingToCapitals() throws {
        let desk = Desk()
        try craft([(Array("A.txt".utf8), "one"), (Array("a.txt".utf8), "two")]).write(to: URL(filePath: desk["Two.zip"]))
        let result = desk.make(.unzip, "Two.zip")
        #expect(result.made.isEmpty && reason(result).contains("capitals") && desk.all == ["Two.zip"])
        try craft([(Array("B/a.txt".utf8), "one"), (Array("b/c.txt".utf8), "two")]).write(to: URL(filePath: desk["Fine.zip"]))
        #expect(desk.make(.unzip, "Fine.zip").count == 2)
    }

    @Test func passesOnTheMarkOfTheInternet() {
        let desk = Desk()
        desk.put("App/run.sh")
        chmod(desk["App/run.sh"], 0o444)
        #expect(desk.make(.zip, "App").made.count == 1)
        let mark = "0083;0;Safari;"
        #expect(setxattr(desk["App.zip"], "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
        #expect(names(desk.make(.unzip, "App.zip")) == ["App 2"])
        for name in ["App 2", "App 2/run.sh"] { #expect(getxattr(desk[name], "com.apple.quarantine", nil, 0, 0, 0) > 0, "\(name)") }
        #expect(access(desk["App 2/run.sh"], W_OK) != 0)
    }

    @Test func saysHowFarItIsAndStops() {
        let desk = Desk()
        let block = String(repeating: "0123456789abcdef", count: 1 << 16)
        for name in ["a", "b"] { desk.put("Big/\(name).bin", String(repeating: block, count: 12)) }
        let seen = Mutex([Int64]())
        let result = Making.run(.zip, [desk["Big"]], progress: { done, all in seen.withLock { $0.append(done) }; #expect(all == 2 * 12 << 20) }, isStopped: { false })
        #expect(result.made.count == 1 && seen.withLock { $0 == $0.sorted() && $0.max()! > 0 })
        let before = desk.all
        let count = Mutex(0)
        let stopped = Making.run(.zip, [desk["Big"]], progress: { _, _ in }, isStopped: { count.withLock { $0 += 1; return $0 > 2 } })
        #expect(stopped.made.isEmpty && stopped.reason == "Stopped." && desk.all == before)
        var counter = Archive.Counter(sizes: ["x/a": 100, "x/b": 50])
        #expect(counter.read("a x/a") && counter.read("Current: x/a (40/100 bytes)") && counter.done == 40 && counter.read("a x/b") && counter.done == 100 && !counter.read("In: 1 files"))
    }

    @Test func readsTheList() {
        let mac = Archive.arrange([.init(path: "Trip/", kind: "d", size: 0), .init(path: "Trip/a.txt", kind: "-", size: 3), .init(path: "Trip/._a.txt", kind: "-", size: 200)])
        #expect(mac.items.map(\.name) == ["Trip", "a.txt"] && mac.files == 1 && mac.bytes == 3)
        #expect(Archive.parse("-rw-r--r--  0 501    20     1234 Dec 26  2025 a  b.txt") == .init(path: "a  b.txt", kind: "-", size: 1234))
        #expect(Archive.parse("lrwxr-xr-x  0 501    0           0 Dec 26 20:21 dir/link -> sub/x.txt")?.path == "dir/link" && Archive.parse("nonsense") == nil)
        #expect(Making.progress(1_234_000_000, of: 3_400_000_000) == "\(1.2.formatted()) of \(3.4.formatted()) GB" && Making.progress(5_400_000, of: 80_000_000) == "5 of 80 MB")
    }
}

/// Needs an empty disk of 12 MB, as made by `hdiutil create -size 12m -fs APFS` or `ExFAT`, at PATHBAR_SMALL_DISK.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PATHBAR_SMALL_DISK"] != nil)) struct SmallDisk {
    /// On exFAT the mark is kept in a file beside each.
    @Test func keepsTheMarkOfTheInternet() throws {
        let disk = ProcessInfo.processInfo.environment["PATHBAR_SMALL_DISK"]! + "/"
        let desk = Desk()
        for name in ["Bag/a.txt", "Bag/b.txt"] { desk.put(name) }
        #expect(desk.make(.zip, "Bag").made.count == 1)
        try FileManager.default.copyItem(atPath: desk["Bag.zip"], toPath: disk + "Bag.zip")
        let mark = "0083;0;Safari;"
        #expect(setxattr(disk + "Bag.zip", "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
        let result = Making.run(.unzip, [disk + "Bag.zip"], progress: { _, _ in }, isStopped: { false })
        #expect(result.made.map(\.path) == [disk + "Bag"] && result.count == 2 && result.bytes == 2, "\(result.reason ?? "none") \(result.count)")
        #expect(getxattr(disk + "Bag/a.txt", "com.apple.quarantine", nil, 0, 0, 0) > 0)
        for name in ["Bag", "Bag.zip"] { try FileManager.default.removeItem(atPath: disk + name) }
    }

    @Test func saysSoAndLeavesNothing() throws {
        let disk = ProcessInfo.processInfo.environment["PATHBAR_SMALL_DISK"]! + "/"
        let desk = Desk()
        desk.picture("a.png", 1600, 1600, .png, noise: true)
        for name in ["a.png", "b.png"] { try FileManager.default.copyItem(atPath: desk["a.png"], toPath: disk + name) }
        let big = Data((0..<5_000_000).map { _ in UInt8.random(in: 0...255) })
        while FileManager.default.createFile(atPath: disk + "rest \(UUID().uuidString)", contents: big.prefix(1_000_000)) {}
        defer { for name in (try? FileManager.default.contentsOfDirectory(atPath: disk)) ?? [] where name.hasPrefix("rest") || name.hasSuffix(".png") { try? FileManager.default.removeItem(atPath: disk + name) } }
        #expect(FileManager.default.createFile(atPath: desk["big.bin"], contents: big) && desk.make(.zip, "big.bin").made.count == 1)
        for number in 1...2 { desk.pdf("\(number).pdf", pages: 3000) }
        // Without a copy on the disk they are made there from links.
        for name in ["big.bin.zip", "1.pdf", "2.pdf"] { symlink(desk[name], disk + "rest " + name) }
        let before = try FileManager.default.contentsOfDirectory(atPath: disk).sorted()
        for (make, names) in [(Make.unzip, ["rest big.bin.zip"]), (.join, ["rest 1.pdf", "rest 2.pdf"])] {
            let result = Making.run(make, names.map { disk + $0 }, progress: { _, _ in }, isStopped: { false })
            #expect(result.made.isEmpty && result.reason?.contains("There is no room for") == true, "\(make) \(result.reason ?? "none") \(result.made.map(\.path))")
        }
        for make in [Make.zip, .convert(.pdf), .convert(.heic), .smaller(.half)] {
            let result = Making.run(make, ["a.png", "b.png"].map { disk + $0 }, progress: { _, _ in }, isStopped: { false })
            #expect(result.made.isEmpty && result.reason?.contains("There is no room for") == true, "\(make) \(result.reason ?? "none") \(result.made.map(\.path))")
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: disk).sorted() == before)
    }
}

@Suite struct Unmaking {
    @Test func onlyWhatWasMade() throws {
        let desk = Desk()
        desk.put("a.txt")
        let made = desk.make(.zip, "a.txt").made
        let gone = Mutex([String]())
        let trash: @Sendable (String) throws -> String = { path in
            try FileManager.default.removeItem(atPath: path)
            gone.withLock { $0.append(path) }
            return "/trash"
        }
        #expect(FileWork.unmake(made, trash: trash).done.count == 1 && desk.all == ["a.txt"])
        // What the person did to it since stays, but looking at it in Finder changes nothing.
        desk.put("Trip/a.txt")
        #expect(desk.make(.zip, "Trip").made.count == 1)
        let folder = desk.make(.unzip, "Trip.zip").made
        desk.put("Trip 2/.DS_Store")
        #expect(FileWork.unmake(folder, trash: trash).done.count == 1)
        let again = desk.make(.unzip, "Trip.zip").made
        desk.put("Trip 2/mine.txt")
        #expect(FileWork.unmake(again, trash: trash).refused.first?.problem == .changed && desk.text("Trip 2/mine.txt") == "x")
        let zip = desk.make(.zip, "Trip/a.txt").made
        let file = try FileHandle(forWritingTo: URL(filePath: zip[0].path))
        try file.seekToEnd()
        try file.write(contentsOf: Data("more".utf8))
        try file.close()
        #expect(FileWork.unmake(zip, trash: trash).refused.first?.problem == .changed)
        for path in [zip[0].path, desk["Trip"], desk["Trip 2"], desk["Trip.zip"]] { try FileManager.default.removeItem(atPath: path) }
        gone.withLock { $0 = Array($0.prefix(1)) }
        desk.put("a.txt.zip", "another")
        #expect(FileWork.unmake(made, trash: trash).refused.first?.problem == .changed && desk.all == ["a.txt", "a.txt.zip"] && gone.withLock { $0.count } == 1)
    }
}
