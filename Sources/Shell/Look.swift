import SwiftUI

/// Settings every app shares, stored under these keys.
enum Key {
    static let appearance = "appearance"
    static let color = "color"
    static let shortcut = "shortcut"
    static let autoUpdate = "autoUpdate"
}

enum Look {
    static let colors: [(name: String, hex: String)] = [
        ("Blue", "338CED"), ("Purple", "9B6BF2"), ("Pink", "EC5E9F"), ("Red", "E5484D"),
        ("Orange", "F2762E"), ("Yellow", "E9B116"), ("Green", "3FAE5A"), ("Graphite", "8E8E93"),
    ]

    /// The chosen color, or the app's own.
    static var color: NSColor { NSColor(hex: UserDefaults.standard.string(forKey: Key.color) ?? "") ?? Mark.color }

    static var appearance: NSAppearance? {
        switch UserDefaults.standard.string(forKey: Key.appearance) {
        case "light": NSAppearance(named: .aqua)
        case "dark": NSAppearance(named: .darkAqua)
        default: nil
        }
    }

    /// Adds a dot to the menu bar icon when a new version is out.
    static func badged(_ image: NSImage) -> NSImage {
        let result = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            let dot = NSRect(x: rect.maxX - 5, y: rect.maxY - 5, width: 5, height: 5)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.3, dy: -1.3)).addClip()
            NSGraphicsContext.current?.cgContext.clear(dot.insetBy(dx: -2, dy: -2))
            NSColor.labelColor.setFill()
            NSBezierPath(ovalIn: dot).fill()
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        result.isTemplate = image.isTemplate
        return result
    }
}

/// Passes the chosen color to everything inside, and redraws when it changes.
struct Themed<Content: View>: View {
    @AppStorage(Key.color) private var color = ""
    /// Rebuilds the content on a color change, for charts that read `Look.color` directly.
    var rebuilds = false
    @ViewBuilder var content: Content

    var body: some View {
        let accent = Color(nsColor: NSColor(hex: color) ?? Mark.color)
        content.environment(\.accent, accent).tint(accent).id(rebuilds ? color : "")
    }
}

private struct AccentKey: EnvironmentKey { static let defaultValue = Color.accentColor }

extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

extension NSImage {
    /// A copy just big enough to show at 32 points. Full app icons are many times larger.
    var thumbnail: NSImage {
        let size = NSSize(width: 32, height: 32)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return self }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }
}

extension Font {
    static let label = Font.system(size: 12, weight: .medium)
    static let value = Font.system(size: 12, weight: .semibold).monospacedDigit()
    static let hero = Font.title.weight(.semibold).monospacedDigit()
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    convenience init?(hex: String) {
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(hex: value)
    }
    var hex: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "" }
        return [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            .map { String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded())) }.joined()
    }
}
