import AppKit
import CoralMac

/// The Coral branch and shield, drawn by the same code `coral install` uses for `Coral.icns`.
public enum BrandMark {
    public static let nsImage: NSImage = {
        if let image = try? AppIcon.image(pixels: 512) {
            return NSImage(cgImage: image, size: NSSize(width: 512, height: 512))
        }
        return NSImage(systemSymbolName: "shield.fill", accessibilityDescription: nil) ?? NSImage()
    }()
}
