import SwiftUI

/// Swap over time, colored by how serious each level is.
struct SwapChart: View {
    var series: Series
    @Binding var hover: Sample?

    private var top: Double { max(Level.criticalGB * 1.2, (series.points.map(\.swap).max() ?? 0) * 1.12) }

    var body: some View {
        GeometryReader { box in
            let size = box.size
            ZStack(alignment: .topLeading) {
                threshold(Level.highGB, "High", size)
                threshold(Level.criticalGB, "Critical", size)
                SwapLine(series: series, top: top, closed: true).fill(zones(opacity: 0.24))
                SwapLine(series: series, top: top, closed: false).stroke(zones(opacity: 1), style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let point = hover ?? series.points.last {
                    let x = series.x(point.time) * size.width
                    if hover != nil {
                        Rectangle().fill(.primary.opacity(0.35)).frame(width: 1, height: size.height).offset(x: x - 0.5)
                    }
                    Circle().fill(Color(nsColor: Level(swapGB: point.swap).color))
                        .frame(width: 9, height: 9)
                        .position(x: x, y: size.height * (1 - point.swap / top))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let at) = phase { hover = series.nearest(at.x / size.width) } else { hover = nil }
            }
        }
        .frame(height: 128)
    }

    private func zones(opacity: Double) -> LinearGradient {
        // Hard stops, not a blend: each band is one level.
        let high = Level.highGB / top, critical = Level.criticalGB / top
        let color = { (level: Level) in Color(nsColor: level.color).opacity(opacity) }
        return LinearGradient(stops: [
            .init(color: color(.normal), location: 0), .init(color: color(.normal), location: high),
            .init(color: color(.high), location: high), .init(color: color(.high), location: critical),
            .init(color: color(.critical), location: critical), .init(color: color(.critical), location: 1),
        ], startPoint: .bottom, endPoint: .top)
    }

    private func threshold(_ gb: Double, _ name: String, _ size: CGSize) -> some View {
        let y = size.height * (1 - gb / top)
        let label = CGSize(width: 88, height: 16)
        // The spot the line crosses least, trying the left and right ends first, above the threshold before below.
        let right = size.width - label.width
        let spots = ([0, right] + stride(from: 12, to: right, by: 12)).flatMap { x in [y - 18, y + 3].map { CGPoint(x: x, y: $0) } }
        let crossings = { (spot: CGPoint) in
            series.points.count { point in
                let x = series.x(point.time) * size.width, line = size.height * (1 - point.swap / top)
                return x >= spot.x - 6 && x <= spot.x + label.width + 6 && line >= spot.y - 3 && line <= spot.y + label.height + 3
            }
        }
        let spot = spots.first { crossings($0) == 0 } ?? spots.min { crossings($0) < crossings($1) } ?? .zero
        return ZStack(alignment: .topLeading) {
            Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }
                .stroke(.secondary.opacity(0.5), style: .init(lineWidth: 1, dash: [6, 4]))
            Text("\(name) \(Int(gb)) GB").font(.label).foregroundStyle(.secondary)
                .frame(width: label.width, height: label.height, alignment: spot.x < size.width / 2 ? .leading : .trailing).offset(x: spot.x, y: spot.y)
        }
    }
}

struct SwapLine: Shape {
    var series: Series
    var top: Double
    var closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for run in series.runs {
            let points = run.map { CGPoint(x: series.x($0.time) * rect.width, y: rect.height * (1 - $0.swap / top)) }
            guard let first = points.first, let last = points.last else { continue }
            if closed {
                path.move(to: CGPoint(x: first.x, y: rect.height))
                points.forEach { path.addLine(to: $0) }
                path.addLine(to: CGPoint(x: last.x, y: rect.height))
                path.closeSubpath()
            } else {
                path.addLines(points)
            }
        }
        return path
    }
}

/// Memory pressure on the same time axis as the chart above it.
struct PressureStrip: View {
    var series: Series
    var hover: Sample?

    var body: some View {
        ZStack {
            ForEach([Pressure.normal, .warning, .critical], id: \.self) { PressureBlocks(series: series, pressure: $0).fill($0.color) }
            if let hover {
                GeometryReader { box in
                    Rectangle().fill(.primary.opacity(0.35)).frame(width: 1).offset(x: series.x(hover.time) * box.size.width - 0.5)
                }
            }
        }
        .frame(height: 8)
    }
}

/// One block for each stretch of time spent at a pressure. Shapes, because a Canvas takes over 100 MB of graphics memory.
private struct PressureBlocks: Shape {
    var series: Series
    var pressure: Pressure

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for run in series.runs {
            var start = 0
            for i in run.indices where i == run.count - 1 || run[i + 1].pressure != run[i].pressure {
                let isLast = i == run.count - 1
                let from = series.x(run[start].time) * rect.width
                let to = series.x(run[isLast ? i : i + 1].time) * rect.width - (isLast ? 0 : 2)
                if run[i].pressure == pressure {
                    path.addRoundedRect(in: CGRect(x: from, y: 0, width: max(3, to - from), height: rect.height), cornerSize: CGSize(width: 2, height: 2))
                }
                start = i + 1
            }
        }
        return path
    }
}

/// The menu bar picture: the last hour of swap, in the color of its current level.
func menuBarImage(_ series: Series) -> NSImage {
    let size = NSSize(width: 18, height: 14)
    let level = Level(swapGB: series.points.last?.swap ?? 0)
    let image = NSImage(size: size, flipped: true) { rect in
        let color = level == .normal ? NSColor.labelColor : level.color
        let top = max(Level.criticalGB * 1.2, (series.points.map(\.swap).max() ?? 0) * 1.05)
        let plot = rect.insetBy(dx: 1, dy: 1)
        color.withAlphaComponent(0.4).setFill()
        color.setStroke()
        for run in series.runs {
            let points = run.map { NSPoint(x: plot.minX + series.x($0.time) * plot.width, y: plot.maxY - $0.swap / top * plot.height) }
            guard let first = points.first, let last = points.last else { continue }
            let area = NSBezierPath(), line = NSBezierPath()
            area.move(to: NSPoint(x: first.x, y: plot.maxY))
            line.move(to: first)
            points.forEach { area.line(to: $0); line.line(to: $0) }
            area.line(to: NSPoint(x: last.x, y: plot.maxY))
            area.close()
            area.fill()
            line.lineWidth = 1.5
            line.lineJoinStyle = .round
            line.lineCapStyle = .round
            line.stroke()
        }
        return true
    }
    image.isTemplate = level == .normal
    return image
}
