import Foundation
import PathbarCore

/// How large the panel is, where it goes, and how it is divided. Remembered.
@MainActor
@Observable
final class PanelLayout {
    /// The panel's size now.
    var size = PanelPlacement.normal(preview: true) { didSet { resized() } }
    /// As the person dragged it; `list` is how wide it really is.
    var wantedList: CGFloat {
        didSet {
            store.set(Double(wantedList), forKey: "listWidth")
            resized()
        }
    }
    var isPreviewShown: Bool {
        didSet {
            store.set(isPreviewShown, forKey: "preview")
            changed()
            resized()
        }
    }
    var mode: PanelPlacement.Mode {
        didSet {
            store.set(mode.rawValue, forKey: "panelPlace")
            changed()
        }
    }
    /// Pictures are shown, which need as much room as the list and the preview do together.
    var isGrid = false { didSet { if isGrid != oldValue, !isPreviewShown { changed() } } }
    var isWide: Bool { isPreviewShown || isGrid }
    /// How many pictures are in a row where they have the whole panel.
    private(set) var pictureSize: Int
    /// Folders that were asked to be pictures, or a list.
    @ObservationIgnored private var asPictures: [String: Bool]
    @ObservationIgnored var changed: () -> Void = {}
    /// The list may be of another width.
    @ObservationIgnored var resized: () -> Void = {}

    @ObservationIgnored private let store: UserDefaults
    /// By screen.
    @ObservationIgnored private var anchors: [String: PanelPlacement.Anchor]
    private static let normalList: CGFloat = 334

    /// The list takes the whole width when there is no preview.
    var list: CGFloat { isPreviewShown ? PanelPlacement.listWidth(wantedList, in: size.width) : size.width }

    init(store: UserDefaults) {
        self.store = store
        wantedList = (store.object(forKey: "listWidth") as? Double).map { CGFloat($0) } ?? Self.normalList
        isPreviewShown = store.object(forKey: "preview") as? Bool ?? true
        pictureSize = (store.object(forKey: "pictureSize") as? Int).flatMap { PictureGrid.sizes.contains($0) ? $0 : nil } ?? PictureGrid.normalSize
        asPictures = store.dictionary(forKey: "asPictures") as? [String: Bool] ?? [:]
        mode = store.string(forKey: "panelPlace").flatMap(PanelPlacement.Mode.init) ?? .remember
        anchors = store.data(forKey: "panelPlaces").flatMap { try? JSONDecoder().decode([String: PanelPlacement.Anchor].self, from: $0) } ?? [:]
    }

    /// Nil when nobody chose for this folder.
    func isAsPictures(_ folder: String) -> Bool? { asPictures[folder] }

    func show(_ folder: String, asPictures isOn: Bool) {
        asPictures[folder] = isOn
        store.set(asPictures, forKey: "asPictures")
    }

    func use(pictureSize size: Int) {
        pictureSize = size
        store.set(size, forKey: "pictureSize")
    }

    private var sizeKey: String { isWide ? "sizeWithPreview" : "size" }

    func frame(on screen: CGRect, _ display: String) -> CGRect {
        let saved = (store.array(forKey: sizeKey) as? [Double]).flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil }
        let size = PanelPlacement.fit(saved ?? PanelPlacement.normal(preview: isWide), in: screen, preview: isWide)
        return PanelPlacement.frame(in: screen, size: size, mode: mode, anchor: anchors[display])
    }

    func rememberPlace(_ frame: CGRect, on screen: CGRect, _ display: String) {
        guard mode == .remember else { return }
        anchors[display] = PanelPlacement.anchor(for: frame, in: screen)
        store.set(try? JSONEncoder().encode(anchors), forKey: "panelPlaces")
    }

    func rememberSize(_ size: CGSize) { store.set([Double(size.width), Double(size.height)], forKey: sizeKey) }

    /// Both sizes, every screen, and the line between list and preview.
    func reset() {
        anchors = [:]
        wantedList = Self.normalList
        for key in ["size", "sizeWithPreview", "panelPlaces", "listWidth"] { store.removeObject(forKey: key) }
    }
}
