import SwiftUI

/// Normalized framing of the original square artwork, shared by chat and the Dock.
struct Portrait: View {
    let image: NSImage
    let size: CGFloat
    var centerX: CGFloat = 0.45
    var topInset: CGFloat = 0.13

    var body: some View {
        let edge = size * 1.55
        Image(nsImage: image).resizable().interpolation(.high)
            .frame(width: edge, height: edge)
            .offset(x: size / 2 - edge * centerX, y: -size * topInset)
            .frame(width: size, height: size, alignment: .topLeading)
            .background(Color(red: 1, green: 0.95, blue: 0.94))
            .clipped()
    }
}
