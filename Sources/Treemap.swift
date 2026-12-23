import SwiftUI

/// Squarified treemap: areas match values, and tiles stay as close to square as they can.
func treemap(_ values: [Double], in rect: CGRect) -> [CGRect] {
    let total = values.reduce(0, +)
    guard total > 0 else { return values.map { _ in .zero } }
    let areas = values.map { $0 / total * rect.width * rect.height }
    var result: [CGRect] = []
    var left = rect
    var index = 0
    while index < areas.count {
        let side = min(left.width, left.height)
        var end = index + 1
        var sum = areas[index]
        func worst(_ range: Range<Int>, _ sum: Double) -> Double {
            let thickness = sum / side
            return range.map { max(thickness * thickness / max(areas[$0], 0.001), areas[$0] / (thickness * thickness)) }.max() ?? .infinity
        }
        while end < areas.count, worst(index..<(end + 1), sum + areas[end]) <= worst(index..<end, sum) {
            sum += areas[end]
            end += 1
        }
        let thickness = side > 0 ? sum / side : 0
        var offset = 0.0
        for i in index..<end {
            let length = thickness > 0 ? areas[i] / thickness : 0
            result.append(left.width >= left.height
                ? CGRect(x: left.minX, y: left.minY + offset, width: thickness, height: length)
                : CGRect(x: left.minX + offset, y: left.minY, width: length, height: thickness))
            offset += length
        }
        if left.width >= left.height { left.origin.x += thickness; left.size.width -= thickness }
        else { left.origin.y += thickness; left.size.height -= thickness }
        index = end
    }
    return result
}

struct Tile: Identifiable {
    var id: String
    var name: String
    var bytes: Double
    var tint: Color
    var icon: Group?
    var part: Part?
}

struct MemoryMap: View {
    var model: Model
    @State private var hovered: String?
    @State private var asking: [Part] = []

    private var open: Group? { model.groups.first { $0.name == model.openGroup } }

    private var tiles: [Tile] {
        guard let open else {
            return model.groups.map { Tile(id: $0.id, name: $0.name, bytes: $0.bytes, tint: Icons.tint($0), icon: $0) }
        }
        let parts = model.parts(of: open)
        let total = parts.reduce(0) { $0 + $1.bytes }
        // Slivers too thin to see are added up instead of drawn.
        let shown = parts.enumerated().filter { $0.offset < 14 && ($0.element.bytes > total * 0.012 || $0.element.stop != nil) }.map(\.element)
        let rest = parts.filter { part in !shown.contains { $0.id == part.id } }
        var tiles = shown.map {
            Tile(id: $0.id, name: $0.count > 1 && $0.stop == nil && open.kind != .docker ? "\($0.name) ×\($0.count)" : $0.name, bytes: $0.bytes, tint: Icons.tint(open), part: $0)
        }
        if rest.reduce(0, { $0 + $1.bytes }) > total * 0.005 {
            tiles.append(Tile(id: open.id + "/rest", name: "\(rest.count) smaller", bytes: rest.reduce(0) { $0 + $1.bytes }, tint: Icons.tint(open)))
        }
        return tiles
    }

    var body: some View {
        VStack(spacing: 8) {
            header.frame(height: 24)
            GeometryReader { box in
                let tiles = tiles
                let rects = treemap(tiles.map(\.bytes), in: CGRect(origin: .zero, size: box.size))
                ZStack(alignment: .topLeading) {
                    ForEach(Array(zip(tiles, rects)), id: \.0.id) { tile, rect in
                        TileView(tile: tile, size: CGSize(width: max(1, rect.width - 2), height: max(1, rect.height - 2)),
                                 hovered: hovered == tile.id, stopping: tile.part.map { model.stopping.contains($0.id) } ?? false,
                                 open: { if let group = tile.icon { show(group.name) } }, stop: { asking = [$0] })
                            .onHover { inside in
                                if inside { hovered = tile.id } else if hovered == tile.id { hovered = nil }
                            }
                            .position(x: rect.midX, y: rect.midY)
                            .transition(.opacity)
                    }
                }
                .animation(.smooth(duration: 0.35), value: tiles.map(\.bytes))
            }
            .frame(height: 238)
            .padding(-1)
            .onHover { model.hoveringTiles = $0 }
        }
    }

    private func show(_ name: String?) {
        asking = []
        hovered = nil
        withAnimation(.smooth(duration: 0.35)) { model.openGroup = name }
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 8) {
            if !asking.isEmpty {
                Text("Stop \(asking.count == 1 ? asking[0].name : "all \(asking.count)")?").font(.value).lineLimit(1)
                Spacer()
                Button("Cancel") { asking = [] }
                Button("Stop") { model.stop(asking); asking = [] }.buttonStyle(.borderedProminent).tint(Color(nsColor: .critical))
            } else if let open {
                Button { show(nil) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.value)
                        GroupIcon(group: open, size: 18)
                        Text(open.name).font(.value).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                readout(open.bytes)
                let stoppable = model.parts(of: open).filter { $0.stop != nil && !model.stopping.contains($0.id) }
                if stoppable.count > 1 { Button("Stop All") { asking = stoppable } }
            } else {
                Text("Memory by app").font(.label).foregroundStyle(.secondary)
                Spacer()
                readout(nil)
            }
        }
        .controlSize(.small)
    }

    /// Names whatever the pointer is on, for tiles too small to hold their own label.
    @ViewBuilder private func readout(_ total: Double?) -> some View {
        if let failure = model.failure {
            Label(failure, systemImage: "exclamationmark.triangle.fill").font(.label).lineLimit(1)
        } else if let tile = tiles.first(where: { $0.id == hovered }) {
            Text(tile.name).font(.label).foregroundStyle(.secondary).lineLimit(1)
            Text(memoryText(tile.bytes)).font(.value)
        } else if let total {
            Text(memoryText(total)).font(.value)
        }
    }
}

struct TileView: View {
    var tile: Tile
    var size: CGSize
    var hovered: Bool
    var stopping: Bool
    var open: () -> Void
    var stop: (Part) -> Void

    /// Names wrap between words, so a tile needs room for the longest word and, if wrapping, a second line.
    private var fitsText: Bool {
        let room = size.width - 14
        let words = tile.name.split { $0 == " " || $0 == "-" }.map { width(String($0) + "-") }
        guard size.height >= 44, width(memoryText(tile.bytes)) + 4 <= room else { return false }
        return width(tile.name) <= room || (size.height >= 82 && (words.max() ?? 0) <= room)
    }
    private var fitsBoth: Bool { fitsText && size.height >= 60 }
    private var showsStop: Bool { tile.part?.stop != nil && size.width >= 34 && size.height >= 34 && (fitsBoth || !fitsText) }

    private func width(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
    }

    var body: some View {
        Button(action: open) { face }
            .buttonStyle(.plain)
            .allowsHitTesting(tile.icon != nil)
            .accessibilityLabel("\(tile.name), \(memoryText(tile.bytes))")
            .overlay(alignment: fitsText ? .topTrailing : .center) { stopButton }
            .frame(width: size.width, height: size.height)
            .opacity(stopping ? 0.55 : 1)
            .contentShape(Rectangle())
    }

    private var face: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tile.tint.opacity(hovered ? 0.52 : 0.38))
            if fitsText, fitsBoth || tile.icon == nil {
                VStack(alignment: .leading, spacing: 0) {
                    if fitsBoth, let icon = tile.icon { GroupIcon(group: icon, size: size.height >= 96 && size.width >= 96 ? 32 : 20) }
                    Spacer(minLength: 0)
                    Text(tile.name).font(.system(size: 12, weight: .semibold)).lineLimit(size.height >= 82 ? 2 : 1)
                    Text(memoryText(tile.bytes)).font(.label.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if let icon = tile.icon, min(size.width, size.height) >= 16 {
                GroupIcon(group: icon, size: min(24, min(size.width, size.height) - 4))
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var stopButton: some View {
        if showsStop, let part = tile.part {
            if stopping {
                ProgressView().controlSize(.small).frame(width: 20, height: 20).padding(5)
            } else {
                Button { stop(part) } label: {
                    Image(systemName: "stop.fill").font(.system(size: 9)).frame(width: 20, height: 20)
                        .background(.primary.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain).help("Stop \(part.name)").accessibilityLabel("Stop \(part.name)").padding(5)
            }
        }
    }
}
