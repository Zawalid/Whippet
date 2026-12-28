import AppKit
import PathbarCore
import SwiftUI

/// The sign macOS has for a place to share to.
struct PlaceIcon: View {
    let place: Sharing.Place
    var size: CGFloat = 18

    var body: some View {
        if let image = ShareDesk.icon(place) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size).foregroundStyle(Theme.text2)
        } else {
            Image(systemName: "square.and.arrow.up").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2).frame(width: size, height: size)
        }
    }
}
