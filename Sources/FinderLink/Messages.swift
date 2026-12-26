import Foundation

/// What was right-clicked in Finder.
public struct MenuQuestion: Codable, Equatable, Sendable {
    /// The empty part of a window, or the Desktop.
    public var isBackground: Bool
    /// The folder shown, when there is one.
    public var folder: String?
    public var items: [String]

    public init(isBackground: Bool, folder: String?, items: [String]) {
        (self.isBackground, self.folder, self.items) = (isBackground, folder, items)
    }
}

/// A line of the menu. The extension knows nothing about what a choice does.
public struct MenuEntry: Codable, Equatable, Sendable {
    public enum Icon: Codable, Equatable, Sendable {
        case symbol(String)
        case app(bundleID: String)
        /// A small PNG, which takes the place of `app` before an answer is sent.
        case picture(Data)
    }

    public var title: String
    public var icon: Icon?
    /// Nil for a line that only opens a submenu.
    public var choice: Int?
    public var entries: [MenuEntry]

    public init(title: String, icon: Icon? = nil, choice: Int? = nil, entries: [MenuEntry] = []) {
        (self.title, self.icon, self.choice, self.entries) = (title, icon, choice, entries)
    }
}

public struct MenuAnswer: Codable, Equatable, Sendable {
    /// Goes back with the choice, so that it can only mean an entry of this very menu.
    public var menu: String
    public var entries: [MenuEntry]

    public init(menu: String, entries: [MenuEntry]) {
        (self.menu, self.entries) = (menu, entries)
    }
}

public enum MenuMessage: Codable, Equatable, Sendable {
    case ask(MenuQuestion)
    case choose(menu: String, choice: Int)
}
