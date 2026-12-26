/// A global shortcut, stored as a key code and Carbon modifier bits.
public struct Shortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    /// The key's own label, for example "L".
    public var key: String

    public static let command: UInt32 = 0x0100
    public static let shift: UInt32 = 0x0200
    public static let option: UInt32 = 0x0800
    public static let control: UInt32 = 0x1000

    public init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// Each key's label, modifiers first.
    public var keys: [String] {
        [(Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")].filter { modifiers & $0.0 != 0 }.map(\.1) + [key]
    }

    public var display: String { keys.joined() }

    /// The same keys, whatever is written on them.
    public func isSame(as other: Shortcut) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }

    public static let openPathbar = Shortcut(keyCode: 49, modifiers: option, key: "Space")
    /// What opened Pathbar before it had Option-Space.
    static let oldOpen = Shortcut(keyCode: 37, modifiers: control | option, key: "L")
    public static let warp = Shortcut(keyCode: 13, modifiers: control | option, key: "W")
}
