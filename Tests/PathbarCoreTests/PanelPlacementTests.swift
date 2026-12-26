import CoreGraphics
import Testing

@testable import PathbarCore

@Suite struct Placement {
    private let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let size = CGSize(width: 680, height: 460)

    @Test func homeIsALittleAboveTheMiddle() {
        let frame = PanelPlacement.frame(in: screen, size: size, mode: .centered, anchor: nil)
        #expect(frame.midX == 800 && frame.midY == 540 && frame.size == size)
    }

    @Test func followsAnotherScreen() {
        let other = CGRect(x: 1600, y: -200, width: 1200, height: 800)
        let frame = PanelPlacement.frame(in: other, size: size, mode: .centered, anchor: nil)
        #expect(frame.midX == other.midX && other.contains(frame))
    }

    @Test func anAnchorBringsBackTheSamePlace() {
        let left = CGRect(x: 100, y: 200, width: 680, height: 460)
        let anchor = PanelPlacement.anchor(for: left, in: screen)
        #expect(PanelPlacement.frame(in: screen, size: size, mode: .remember, anchor: anchor) == left)
        #expect(PanelPlacement.frame(in: screen, size: size, mode: .centered, anchor: anchor) != left)
    }

    /// A screen that was larger when the panel was left there.
    @Test func opensWholeOnASmallerScreen() {
        let anchor = PanelPlacement.anchor(for: CGRect(x: 2800, y: 40, width: 980, height: 560), in: CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let small = CGRect(x: 0, y: 0, width: 1280, height: 700)
        let frame = PanelPlacement.frame(in: small, size: CGSize(width: 980, height: 560), mode: .remember, anchor: anchor)
        #expect(small.contains(frame))
    }

    @Test func underTheMenuBar() {
        let frame = PanelPlacement.frame(in: screen, size: size, mode: .underMenuBar, anchor: nil)
        #expect(frame.midX == 800 && frame.maxY == 988)
    }

    @Test func catchesWithinTwelvePoints() {
        let home = PanelPlacement.frame(in: screen, size: size, mode: .centered, anchor: nil)
        let near = PanelPlacement.snap(home.offsetBy(dx: 11, dy: -12), in: screen)
        #expect(near.frame == home && near.guides.count == 3 && near.guides.allSatisfy(\.isActive))
        let far = PanelPlacement.snap(home.offsetBy(dx: 13, dy: -13), in: screen)
        #expect(far.frame == home.offsetBy(dx: 13, dy: -13) && far.guides.allSatisfy { !$0.isActive })
    }

    @Test func staysOnTheScreen() {
        #expect(PanelPlacement.clamp(CGRect(x: -50, y: 900, width: 680, height: 460), to: screen) == CGRect(x: 0, y: 540, width: 680, height: 460))
    }

    // MARK: Size

    @Test func sizesHaveLimits() {
        #expect(PanelPlacement.fit(CGSize(width: 100, height: 100), in: screen, preview: false) == CGSize(width: 520, height: 360))
        #expect(PanelPlacement.fit(CGSize(width: 100, height: 100), in: screen, preview: true) == CGSize(width: 760, height: 360))
        #expect(PanelPlacement.fit(CGSize(width: 9000, height: 9000), in: screen, preview: true) == screen.size)
        // A screen smaller than the smallest size.
        #expect(PanelPlacement.fit(size, in: CGRect(x: 0, y: 0, width: 640, height: 300), preview: true) == CGSize(width: 640, height: 300))
    }

    @Test func theOtherEdgeStays() {
        let start = CGRect(x: 400, y: 300, width: 680, height: 460)
        let left = PanelPlacement.resize(start, edges: .left, by: CGSize(width: -60, height: 5), in: screen, preview: false)
        #expect(left == CGRect(x: 340, y: 300, width: 740, height: 460))
        let corner = PanelPlacement.resize(start, edges: [.right, .bottom], by: CGSize(width: 20, height: -30), in: screen, preview: false)
        #expect(corner == CGRect(x: 400, y: 270, width: 700, height: 490))
        let top = PanelPlacement.resize(start, edges: .top, by: CGSize(width: 9, height: 40), in: screen, preview: false)
        #expect(top == CGRect(x: 400, y: 300, width: 680, height: 500))
    }

    @Test(arguments: [PanelPlacement.Edges.left, .right, .top, .bottom, [.left, .top], [.right, .bottom]])
    func theSmallestSizeHoldsFromEveryEdge(_ edges: PanelPlacement.Edges) {
        let start = CGRect(x: 400, y: 300, width: 680, height: 460)
        let inward = CGSize(width: edges.contains(.left) ? 2000 : -2000, height: edges.contains(.bottom) ? 2000 : -2000)
        let frame = PanelPlacement.resize(start, edges: edges, by: inward, in: screen, preview: false)
        if !edges.isDisjoint(with: [.left, .right]) { #expect(frame.width == 520) }
        if !edges.isDisjoint(with: [.top, .bottom]) { #expect(frame.height == 360) }
        if edges.contains(.left) { #expect(frame.maxX == start.maxX) }
        if edges.contains(.right) { #expect(frame.minX == start.minX) }
        if edges.contains(.bottom) { #expect(frame.maxY == start.maxY) }
        if edges.contains(.top) { #expect(frame.minY == start.minY) }
    }

    @Test func anEdgeStopsAtTheScreen() {
        let start = CGRect(x: 400, y: 300, width: 680, height: 460)
        let frame = PanelPlacement.resize(start, edges: [.left, .bottom], by: CGSize(width: -5000, height: -5000), in: screen, preview: false)
        #expect(frame.minX == 0 && frame.minY == 0 && frame.maxX == start.maxX && frame.maxY == start.maxY)
    }

    @Test func theLineBetweenListAndPreview() {
        #expect(PanelPlacement.listWidth(410, in: 980) == 410)
        #expect(PanelPlacement.listWidth(10, in: 980) == 300)
        #expect(PanelPlacement.listWidth(900, in: 980) == 700)
        #expect(PanelPlacement.listWidth(410, in: 500) == 300)
    }
}
