import Foundation

/// How an editor is told to go to a line.
public enum EditorLine {
    /// The program that comes with the app, and what to give it. Nil for apps that cannot do it.
    public static func command(_ bundleID: String, app: String, file: String, line: Int) -> (program: String, words: [String])? {
        // None of them may take a path for something else.
        guard file.hasPrefix("/"), line > 0 else { return nil }
        let place = "\(file):\(line)"
        // Visual Studio Code takes every colon for one before a line.
        func code(_ name: String) -> (String, [String])? { file.contains(":") ? nil : ("\(app)/Contents/Resources/app/bin/\(name)", ["--goto", place]) }
        switch bundleID {
        case "com.microsoft.VSCode": return code("code")
        case "com.microsoft.VSCodeInsiders": return code("code-insiders")
        case "com.vscodium": return code("codium")
        case "com.todesktop.230313mzl4w4u92": return code("cursor")
        case "com.exafunction.windsurf": return code("windsurf")
        case "dev.zed.Zed", "dev.zed.Zed-Preview": return ("\(app)/Contents/MacOS/cli", [place])
        case "com.sublimetext.4", "com.sublimetext.3": return ("\(app)/Contents/SharedSupport/bin/subl", [place])
        case "com.apple.dt.Xcode": return ("\(app)/Contents/Developer/usr/bin/xed", ["--line", String(line), file])
        default: return nil
        }
    }
}
