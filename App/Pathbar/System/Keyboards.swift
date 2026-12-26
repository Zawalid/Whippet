import Carbon.HIToolbox
import PathbarCore

/// The keyboard layouts turned on in System Settings, and what their keys write.
@MainActor
enum Keyboards {
    private static var known: (names: [String], keyboards: [Keyboard]) = ([], [])

    /// Read again only when others were turned on.
    static func enabled() -> [Keyboard] {
        var sources = layouts(all: false)
        // With no Latin one turned on, macOS still uses one for shortcuts.
        if let latin = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), !sources.contains(where: { name($0) == name(latin) }) { sources.append(latin) }
        let names = sources.map(name)
        if names != known.names { known = (names, sources.compactMap(read)) }
        return known.keyboards
    }

    /// Any that macOS comes with, for checks that do not depend on this Mac's settings.
    static func named(_ names: [String]) -> [Keyboard] {
        let all = layouts(all: true)
        return names.compactMap { wanted in all.first { name($0) == wanted }.flatMap(read) }
    }

    private static func layouts(all: Bool) -> [TISInputSource] {
        let filter = [kTISPropertyInputSourceType: kTISTypeKeyboardLayout] as CFDictionary
        return TISCreateInputSourceList(filter, all)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func value<T>(_ source: TISInputSource, _ key: CFString, as type: T.Type) -> T? {
        TISGetInputSourceProperty(source, key).flatMap { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() as? T }
    }

    private static func name(_ source: TISInputSource) -> String { value(source, kTISPropertyInputSourceID, as: String.self) ?? "" }

    private static func read(_ source: TISInputSource) -> Keyboard? {
        guard let data = value(source, kTISPropertyUnicodeKeyLayoutData, as: Data.self) else { return nil }
        let code = value(source, kTISPropertyInputSourceLanguages, as: [String].self)?.first
        let language = code.flatMap { Locale(identifier: "en").localizedString(forLanguageCode: $0) } ?? value(source, kTISPropertyLocalizedName, as: String.self) ?? "another keyboard"
        var writes: [Keyboard.Key: String] = [:]
        data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            // The letters, digits and signs. What comes after them is the number pad and keys that write nothing.
            for key in UInt16(0)...50 {
                for isShifted in [false, true] {
                    var (dead, length): (UInt32, Int) = (0, 0)
                    var letters = [UniChar](repeating: 0, count: 8)
                    let shift = isShifted ? UInt32(shiftKey >> 8) & 0xFF : 0
                    let status = UCKeyTranslate(
                        layout, key, UInt16(kUCKeyActionDown), shift, UInt32(LMGetKbdType()), OptionBits(1 << kUCKeyTranslateNoDeadKeysBit), &dead, letters.count, &length, &letters)
                    let text = String(utf16CodeUnits: letters, count: length)
                    if status == noErr, length > 0, text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) { writes[.init(key, isShifted: isShifted)] = text }
                }
            }
        }
        return writes.isEmpty ? nil : Keyboard(language: language, writes: writes)
    }
}
