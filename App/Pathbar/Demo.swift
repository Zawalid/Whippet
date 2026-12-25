import AppKit
import PathbarCore

/// `--demo [bar|command|settings] [light|dark]` shows the interface on sample data, over a backdrop, without touching
/// Finder. It prints the backdrop's screen rectangle for a screenshot.
@MainActor
struct Demo {
    let scene: String
    let appearance: String

    init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "--demo") else { return nil }
        let rest = Array(arguments.dropFirst(index + 1))
        scene = rest.first ?? "bar"
        appearance = rest.count > 1 ? rest[1] : "dark"
    }

    private static var retained: [AnyObject] = []

    func run(bar: BarController, preferences: Preferences) {
        NSApp.appearance = NSAppearance(named: appearance == "light" ? .aqua : .darkAqua)
        let area = NSRect(x: 120, y: 120, width: 960, height: 700)
        let backdrop = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.level = .floating
        backdrop.contentView = Backdrop(dark: appearance != "light")
        backdrop.orderFrontRegardless()
        Self.retained.append(backdrop)

        if scene == "settings" {
            let window = SettingsWindow(size: NSSize(width: 560, height: 660), view: SettingsView(preferences: preferences))
            window.present()
            Self.retained.append(window)
            if let shown = NSApp.window(withWindowNumber: window.number) {
                shown.level = .popUpMenu
                shown.setFrameOrigin(NSPoint(x: area.midX - 280, y: area.midY - 330))
            }
        } else {
            let folder = NSHomeDirectory() + "/Personal/Projects/Embers"
            bar.model.sample = { _ in
                .entries(["build", "docs", "Sources", "Tests"].map { Entry(name: $0, isFolder: true) }
                    + [Entry(name: "README.md", isFolder: false)])
            }
            bar.show(FinderContext(windowID: 1, folder: folder, frame: area.insetBy(dx: 40, dy: 20)))
            if scene == "command" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { bar.model.edited("warp") } }
            // The demo has to stay up while another process takes the picture.
            NSApp.windows.compactMap { $0 as? BarPanel }.forEach { $0.delegate = nil }
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        print("\(Int(area.minX)),\(Int(top - area.maxY)),\(Int(area.width)),\(Int(area.height))")
        fflush(stdout)
    }
}

private final class Backdrop: NSView {
    let dark: Bool

    init(dark: Bool) {
        self.dark = dark
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let base = dark ? NSColor(srgbRed: 0.12, green: 0.29, blue: 0.28, alpha: 1) : NSColor(srgbRed: 0.87, green: 0.91, blue: 0.90, alpha: 1)
        base.setFill()
        bounds.fill()
        let warm = dark ? NSColor(srgbRed: 0.63, green: 0.42, blue: 0.27, alpha: 1) : NSColor(srgbRed: 0.93, green: 0.85, blue: 0.78, alpha: 1)
        NSGradient(starting: warm, ending: warm.withAlphaComponent(0))?.draw(
            fromCenter: NSPoint(x: bounds.width * 0.84, y: bounds.height * 0.88), radius: 0,
            toCenter: NSPoint(x: bounds.width * 0.84, y: bounds.height * 0.88), radius: bounds.width * 0.5, options: [])
        // Something behind the glass to blur.
        (dark ? NSColor(white: 0.13, alpha: 0.95) : NSColor(white: 1, alpha: 0.95)).setFill()
        NSBezierPath(roundedRect: NSRect(x: 40, y: 60, width: 620, height: 520), xRadius: 18, yRadius: 18).fill()
        NSColor(srgbRed: 0.37, green: 0.71, blue: 0.93, alpha: 1).setFill()
        for column in 0..<4 {
            NSBezierPath(roundedRect: NSRect(x: 80 + column * 130, y: 440, width: 70, height: 56), xRadius: 8, yRadius: 8).fill()
        }
    }
}
