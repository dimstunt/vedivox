import AppKit

/// A view's image that does not depend on the display: sRGB and two pixels per
/// point. The library's own `NSView` strategy takes both from the screen, so a
/// plugged-in monitor changed the shade of every reference.
@MainActor
func stableImage(of view: NSView) -> NSImage {
    let size = view.bounds.size
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!.retagging(with: .sRGB)!
    bitmap.size = size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let image = NSImage(size: size)
    image.addRepresentation(bitmap)
    return image
}
