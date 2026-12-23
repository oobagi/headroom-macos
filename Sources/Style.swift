import AppKit
import SwiftUI

extension NSColor {
    static let warning = NSColor(hex: 0xFBB315)
    static let critical = NSColor(hex: 0xDC3C3D)
}

extension Level {
    var color: NSColor {
        switch self {
        case .normal: Look.color
        case .high: .warning
        case .critical: .critical
        }
    }
}

extension Pressure {
    var color: Color {
        switch self {
        case .normal: Color.primary.opacity(0.14)
        case .warning: Color(nsColor: .warning)
        case .critical: Color(nsColor: .critical)
        }
    }
}

func memoryText(_ bytes: Double) -> String {
    bytes >= bytesPerGB ? String(format: "%.1f GB", bytes / bytesPerGB) : String(format: "%.0f MB", bytes / 1_048_576)
}

/// App icons and the color each one is mostly made of.
@MainActor
enum Icons {
    private static var images: [String: NSImage] = [:]
    private static var tints: [String: Color] = [:]

    static func image(_ bundle: String) -> NSImage {
        if let image = images[bundle] { return image }
        let image = NSWorkspace.shared.icon(forFile: bundle).thumbnail
        images[bundle] = image
        return image
    }

    static func symbol(_ group: Group) -> String {
        switch group.kind {
        case .docker: "shippingbox.fill"
        case .simulators, .emulator: "iphone"
        case .system: "apple.logo"
        case .other: "square.grid.2x2.fill"
        case .tool, .app: "terminal.fill"
        }
    }

    static func tint(_ group: Group) -> Color {
        if group.kind == .docker { return Color(nsColor: NSColor(hex: 0x338CED)) }
        if let color = toolTints[group.name] { return Color(nsColor: NSColor(hex: color)) }
        guard let bundle = group.bundle else { return .gray }
        if let tint = tints[bundle] { return tint }
        let tint = dominantColor(image(bundle))
        tints[bundle] = tint
        return tint
    }

    private static let toolTints: [String: UInt32] = ["Node": 0x5FA04E, "Python": 0xD28E05, "Java": 0xE76624, "ffmpeg": 0x00A888]
}

struct GroupIcon: View {
    var group: Group
    var size: CGFloat

    var body: some View {
        if let bundle = group.bundle {
            Image(nsImage: Icons.image(bundle)).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: Icons.symbol(group)).font(.system(size: size * 0.68)).foregroundStyle(.secondary).frame(width: size, height: size)
        }
    }
}
