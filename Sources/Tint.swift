import AppKit
import SwiftUI

/// The color an app icon is mostly made of.
func dominantColor(_ image: NSImage) -> Color {
    let side = 24
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return .gray }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
    NSGraphicsContext.restoreGraphicsState()
    // Colorful pixels vote for one of 12 hues; the winning hue's average is the tint.
    var bins = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
    var visible = 0.0
    for x in 0..<side {
        for y in 0..<side {
            guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            visible += pixel.alphaComponent
            let weight = Double(pixel.saturationComponent * pixel.brightnessComponent * pixel.alphaComponent)
            let bin = min(11, Int(pixel.hueComponent * 12))
            bins[bin].weight += weight
            bins[bin].r += weight * pixel.redComponent
            bins[bin].g += weight * pixel.greenComponent
            bins[bin].b += weight * pixel.blueComponent
        }
    }
    guard let best = bins.max(by: { $0.weight < $1.weight }), best.weight > visible * 0.02 else { return .gray }
    return Color(.sRGB, red: best.r / best.weight, green: best.g / best.weight, blue: best.b / best.weight)
}
