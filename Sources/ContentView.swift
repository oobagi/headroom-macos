import SwiftUI

struct ContentView: View {
    @Bindable var model: Model
    @ObservedObject var updater: Updater
    @AppStorage(HeadroomKey.showsApps) private var showsApps = true
    @AppStorage(HeadroomKey.showsCPU) private var showsCPU = true
    @AppStorage(HeadroomKey.showsDisk) private var showsDisk = true
    @State private var hover: Sample?

    var body: some View {
        VStack(spacing: 12) {
            swap
            UpdateRow(updater: updater)
            if showsApps {
                Divider()
                MemoryMap(model: model)
            }
            if showsCPU || showsDisk {
                Divider()
                HStack(alignment: .top, spacing: 24) {
                    if showsCPU { CPUView(load: model.cpu, busiest: model.busiest) }
                    if showsDisk { DiskView(disk: model.disk, swapGB: model.swapFiles, level: Level(swapGB: model.swap)) }
                }
            }
        }
        .padding(16)
        .frame(width: 372)
    }

    private var swap: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(hover.map { "Swap at \(clock($0.time))" } ?? "Swap").font(.label).foregroundStyle(.secondary)
                    Text(String(format: "%.1f GB", hover?.swap ?? model.swap)).font(.hero)
                }
                Spacer()
                Picker("Range", selection: $model.span) { ForEach(Span.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().tint(.gray)
                OptionsButton()
            }
            SwapChart(series: model.series, hover: $hover)
            VStack(spacing: 6) {
                let pressure = hover?.pressure ?? model.pressure
                HStack(spacing: 5) {
                    Text("Memory pressure").foregroundStyle(.secondary)
                    Spacer()
                    if pressure != .normal { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(pressure.color) }
                    Text(pressure.name).fontWeight(.semibold)
                }
                PressureStrip(series: model.series, hover: hover)
                HStack {
                    Text(clock(model.series.start))
                    Spacer()
                    Text("Now")
                }
                .foregroundStyle(.secondary)
            }
            .font(.label)
        }
    }

    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// Total CPU use and the three apps using the most. Each bar is that app's share of the whole Mac.
struct CPUView: View {
    var load: Double
    var busiest: [Group]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("CPU").foregroundStyle(.secondary)
                Spacer()
                Text(percent(load)).font(.value)
            }
            VStack(spacing: 2) {
                ForEach(busiest) { group in
                    HStack(spacing: 5) {
                        GroupIcon(group: group, size: 16)
                        Text(group.name).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(percent(group.cpu)).font(.value)
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 22)
                    .background(alignment: .leading) {
                        GeometryReader { box in
                            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Icons.tint(group).opacity(0.5))
                                .frame(width: max(5, box.size.width * min(1, group.cpu)))
                        }
                    }
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .frame(height: 70, alignment: .top)
            .animation(.smooth(duration: 0.4), value: busiest.map(\.cpu))
        }
        .font(.label)
        .frame(maxWidth: .infinity)
    }

    private func percent(_ share: Double) -> String { String(format: "%.0f%%", share * 100) }
}

/// The disk as 48 equal squares, with swap's share picked out.
struct DiskView: View {
    var disk: Disk
    var swapGB: Double
    var level: Level

    @AppStorage(HeadroomKey.lowDisk) private var lowDisk = 20.0
    @Environment(\.accent) private var accent
    private let columns = 12, rows = 4
    private var swapDecimal: Double { swapGB * bytesPerGB / 1e9 }
    private var swapColor: Color { Color(nsColor: level.color) }
    private var low: Bool { disk.free < lowDisk }

    var body: some View {
        let cell = max(1, disk.total) / Double(columns * rows)
        let free = Int((disk.free / cell).rounded())
        let swap = swapDecimal < 0.5 ? 0 : max(1, Int((swapDecimal / cell).rounded()))
        let used = columns * rows - free - swap
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("Disk").foregroundStyle(.secondary)
                Spacer()
                if low { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(nsColor: .critical)) }
                Text(String(format: "%.0f GB free", disk.free)).font(.value)
            }
            Canvas { context, size in
                let gap = 2.0
                let width = (size.width - gap * Double(columns - 1)) / Double(columns)
                let height = (size.height - gap * Double(rows - 1)) / Double(rows)
                for index in 0..<(columns * rows) {
                    // Fills column by column, left to right.
                    let column = index / rows, row = index % rows
                    let rect = CGRect(x: Double(column) * (width + gap), y: Double(row) * (height + gap), width: width, height: height)
                    let color = index < used ? Color.primary.opacity(0.3) : index < used + swap ? swapColor : accent.opacity(0.18)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                }
            }
            .frame(height: 46)
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(swapColor).frame(width: 9, height: 9)
                Text("Swap files")
                Spacer()
                Text(String(format: "%.0f GB", swapDecimal)).font(.value)
            }
            .frame(height: 16)
        }
        .font(.label)
        .frame(maxWidth: .infinity)
    }
}
