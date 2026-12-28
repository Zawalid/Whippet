import Foundation

/// A folder worked on in the app in front: the project it is in, or else itself.
public struct FrontProject: Equatable, Sendable {
    public var path: String
    /// What is inside a project is in it too. A folder that is in none is only itself.
    public var isProject: Bool

    public init(path: String, isProject: Bool = true) { (self.path, self.isProject) = (path, isProject) }

    public func holds(_ folder: String?) -> Bool {
        guard let folder else { return false }
        return folder == path || isProject && folder.hasPrefix(path + "/")
    }
}

/// What the app in front has open, most likely first.
public struct FrontFound: Equatable, Sendable {
    public var app: String
    public var projects: [FrontProject]

    public init(app: String, projects: [FrontProject] = []) { (self.app, self.projects) = (app, projects) }

    /// The one a folder is in. A project inside another counts as the inner one.
    private func place(of folder: String?) -> Int? {
        projects.indices.filter { projects[$0].holds(folder) }.max { projects[$0].path.count < projects[$1].path.count }
    }

    /// Nothing, when the person is in the only one already.
    public func offered(in folder: String?) -> [FrontProject] {
        projects.count == 1 && projects[0].holds(folder) ? [] : projects
    }

    /// Where the key goes from a folder: the first, and from one of them the one after it.
    public func next(after folder: String?) -> FrontProject? {
        let offered = offered(in: folder)
        guard !offered.isEmpty else { return nil }
        return offered[place(of: folder).map { ($0 + 1) % offered.count } ?? 0]
    }
}
