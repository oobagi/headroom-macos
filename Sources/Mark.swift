import AppKit

/// A line climbing toward a ceiling, drawn in a 22 by 18 box.
enum Mark {
    static let color = NSColor(srgbRed: 0.2, green: 0.55, blue: 0.93, alpha: 1)
    static let tile = [
        NSColor(srgbRed: 0.07, green: 0.2, blue: 0.53, alpha: 1),
        NSColor(srgbRed: 0.12, green: 0.38, blue: 0.79, alpha: 1),
        NSColor(srgbRed: 0.27, green: 0.63, blue: 0.97, alpha: 1),
    ]

    static func draw(_ color: NSColor) {
        color.setStroke()
        color.setFill()
        let ceiling = NSBezierPath()
        ceiling.lineWidth = 2
        ceiling.lineCapStyle = .round
        for x in [3.0, 9.2, 15.4] {
            ceiling.move(to: NSPoint(x: x, y: 16))
            ceiling.line(to: NSPoint(x: x + 3.6, y: 16))
        }
        ceiling.stroke()
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 2.5, y: 5))
        line.curve(to: NSPoint(x: 9, y: 8.4), controlPoint1: NSPoint(x: 5.2, y: 5), controlPoint2: NSPoint(x: 6.2, y: 8.4))
        line.curve(to: NSPoint(x: 13.4, y: 6.2), controlPoint1: NSPoint(x: 11, y: 8.4), controlPoint2: NSPoint(x: 11.6, y: 6.2))
        line.curve(to: NSPoint(x: 19.5, y: 12), controlPoint1: NSPoint(x: 16.4, y: 6.2), controlPoint2: NSPoint(x: 16.6, y: 12))
        let area = line.copy() as! NSBezierPath
        area.line(to: NSPoint(x: 19.5, y: 1.5))
        area.line(to: NSPoint(x: 2.5, y: 1.5))
        area.close()
        color.withAlphaComponent(color.alphaComponent * 0.35).setFill()
        area.fill()
        line.lineWidth = 2.6
        line.lineCapStyle = .round
        line.lineJoinStyle = .round
        line.stroke()
    }
}
