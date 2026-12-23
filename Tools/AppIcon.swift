import SwiftUI

@main
struct AppIcon {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let input = URL(fileURLWithPath: "Resources/Faces/neutral.png")
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let image = NSImage(contentsOf: input) else { throw CocoaError(.fileReadCorruptFile) }
        let icon = Portrait(image: image, size: 824)
            .clipShape(RoundedRectangle(cornerRadius: 184, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 18, y: 14)
            .frame(width: 1024, height: 1024)
        guard let rendered = ImageRenderer(content: icon).cgImage,
              let png = NSBitmapImageRep(cgImage: rendered).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: output)
    }
}
