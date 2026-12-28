import Foundation
import Testing

@testable import PathbarCore

struct SharingTests {
    /// A made-up home with a file, a folder, a link to the file and one that leads nowhere.
    private func home() throws -> String {
        let home = URL.temporaryDirectory.appending(path: "sharing-\(UUID().uuidString)").resolvingSymlinksInPath().path(percentEncoded: false).replacing(/\/$/, with: "")
        try FileManager.default.createDirectory(atPath: home + "/Documents/Trip", withIntermediateDirectories: true)
        try "a".write(toFile: home + "/a.txt", atomically: true, encoding: .utf8)
        try "b".write(toFile: home + "/Documents/b.txt", atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(atPath: home + "/link", withDestinationPath: home + "/a.txt")
        try FileManager.default.createSymbolicLink(atPath: home + "/broken", withDestinationPath: home + "/never")
        return home
    }

    private func look(_ paths: [String], _ home: String, hasAccess: Bool = true) -> Result<[String], Sharing.Problem> {
        Sharing.look(paths, home: home, hasAccess: hasAccess) { $0.contains("cloud") }
    }

    @Test func filesAndFoldersAreHandedOverAsTheyAre() throws {
        let home = try home()
        #expect(look([home + "/a.txt", home + "/Documents/Trip"], home) == .success([home + "/a.txt", home + "/Documents/Trip"]))
    }

    @Test func aLinkIsHandedOverAsWhatItLeadsTo() throws {
        let home = try home()
        #expect(look([home + "/link"], home) == .success([home + "/a.txt"]))
        #expect(look([home + "/broken"], home) == .failure(.gone("broken")))
    }

    @Test func wholeDisksAndHomeAreTooMuch() throws {
        let home = try home()
        #expect(look([home], home) == .failure(.tooMuch("Home")))
        #expect(look(["/"], home) == .failure(.tooMuch("The whole disk")))
        #expect(look(["/Volumes/Backup"], home) == .failure(.tooMuch("Backup")))
    }

    @Test func foldersMacOSKeepsClosedAreNotRead() throws {
        let home = try home()
        #expect(look([home + "/Documents/b.txt"], home, hasAccess: false) == .failure(.closed("b.txt")))
        #expect(look([home + "/Documents/b.txt"], home) == .success([home + "/Documents/b.txt"]))
    }

    @Test func whatIsOnlyInTheCloudStaysThere() throws {
        let home = try home()
        for name in ["far cloud.txt", "other cloud.txt"] { try "x".write(toFile: home + "/" + name, atomically: true, encoding: .utf8) }
        #expect(look([home + "/a.txt", home + "/far cloud.txt"], home) == .failure(.cloud("far cloud.txt", count: 1)))
        #expect(look([home + "/far cloud.txt", home + "/other cloud.txt"], home) == .failure(.cloud("far cloud.txt", count: 2)))
    }

    @Test func aFileThatCannotBeReadSaysSo() throws {
        let home = try home()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: home + "/a.txt")
        #expect(look([home + "/a.txt"], home) == .failure(.unreadable("a.txt")))
    }

    @Test func veryManyAreRefusedBeforeTheDiskIsAsked() throws {
        let home = try home()
        #expect(look(Array(repeating: home + "/a.txt", count: Sharing.most + 1), home) == .failure(.tooMany))
        #expect(look(Array(repeating: home + "/a.txt", count: Sharing.most), home) == .success(Array(repeating: home + "/a.txt", count: Sharing.most)))
    }

    @Test func thePlacesKeepOneOrder() {
        #expect(Sharing.ordered([.photos, .messages, .airDrop, .mail]) == [.airDrop, .mail, .messages, .photos])
        #expect(Sharing.ordered([]).isEmpty)
    }

    @Test func cancellingIsNotAFailure() {
        #expect(Sharing.failed(.mail, "a.txt", CocoaError(.userCancelled)) == nil)
        let error = NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "No account is set up"])
        #expect(Sharing.failed(.mail, "a.txt", error) == "Mail could not share a.txt. No account is set up.")
        #expect(Sharing.failed(nil, "2 items", error) == "Could not share 2 items. No account is set up.")
    }

    @Test func theWords() {
        #expect(Sharing.cannotTake(.airDrop, "a.txt") == "AirDrop cannot take a.txt.")
        #expect(Sharing.nothing == "AirDrop, Mail and Messages cannot take this.")
        #expect(Sharing.Problem.cloud("a", count: 3).words == "3 of these are only in the cloud. Download them first.")
    }

    @Test func rowsThatAreNotFilesAreNotShared() {
        let file = LauncherRow(path: "/u/a.txt", name: "a.txt", isFolder: false)
        let actions = ItemAction.available(for: file, commands: [], isPinned: false, canChange: true)
        #expect(actions.firstIndex(of: .share) == actions.firstIndex(of: .airDrop).map { $0 + 1 })
        #expect(ItemAction.available(for: LauncherRow(kind: .thisFolder, path: "/u", name: "u", isFolder: true), commands: [], isPinned: false, canChange: true).contains(.share))
        #expect(ItemAction.available(forSeveral: [file, file], commands: [], canChange: true).contains(.airDrop))
        #expect(!ItemAction.available(forCommit: true).contains(.share))
        #expect(!ItemAction.available(forScriptIn: nil, wasRun: false).contains(.share))
    }
}
