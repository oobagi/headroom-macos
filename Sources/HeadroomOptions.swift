import SwiftUI

enum HeadroomKey {
    static let menuStyle = "menuStyle"
    static let menuValue = "menuValue"
    static let showsApps = "showsApps"
    static let showsCPU = "showsCPU"
    static let showsDisk = "showsDisk"
    static let customLevels = "customLevels"
    static let high = "highSwapGB"
    static let critical = "criticalSwapGB"
    static let lowDisk = "lowDiskGB"
    static let alerts = "alerts"
    static let span = "span"
    static let afterStop = "afterStoppingContainers"
}

struct HeadroomOptions: View {
    @AppStorage(HeadroomKey.menuStyle) private var menuStyle = "both"
    @AppStorage(HeadroomKey.menuValue) private var menuValue = "swap"
    @AppStorage(HeadroomKey.showsApps) private var showsApps = true
    @AppStorage(HeadroomKey.showsCPU) private var showsCPU = true
    @AppStorage(HeadroomKey.showsDisk) private var showsDisk = true
    @AppStorage(HeadroomKey.customLevels) private var customLevels = false
    @AppStorage(HeadroomKey.high) private var high = Level.automatic.high
    @AppStorage(HeadroomKey.critical) private var critical = Level.automatic.critical
    @AppStorage(HeadroomKey.lowDisk) private var lowDisk = 20.0
    @AppStorage(HeadroomKey.alerts) private var alerts = "critical"
    @AppStorage(HeadroomKey.afterStop) private var afterStop = ""

    var body: some View {
        Section("Menu bar") {
            Picker("Show", selection: $menuStyle) {
                Text("Chart and Number").tag("both")
                Text("Chart").tag("chart")
                Text("Number").tag("number")
            }
            Picker("Number", selection: $menuValue) {
                Text("Swap Used").tag("swap")
                Text("CPU").tag("cpu")
                Text("Free Disk Space").tag("disk")
            }
            .disabled(menuStyle == "chart")
        }
        Section("Panel") {
            Toggle("Memory by app", isOn: $showsApps)
            Toggle("CPU", isOn: $showsCPU)
            Toggle("Disk", isOn: $showsDisk)
        }
        Section("Warnings") {
            Picker("Swap levels", selection: $customLevels) {
                Text("Match This Mac (\(Int(Level.automatic.high)) and \(Int(Level.automatic.critical)) GB)").tag(false)
                Text("Custom").tag(true)
            }
            if customLevels {
                amount("High", Binding(get: { high }, set: { high = $0; critical = max(critical, $0 + 1) }), 1...200)
                amount("Critical", Binding(get: { critical }, set: { critical = $0; high = min(high, $0 - 1) }), 2...201)
            }
            amount("Low disk space", $lowDisk, 5...500, step: 5)
            Picker("Notify me when swap is", selection: $alerts) {
                Text("Critical").tag("critical")
                Text("High").tag("high")
                Text("Never").tag("never")
            }
        }
        Section {
            TextField("Run after stopping containers", text: $afterStop, prompt: Text("Shell command"))
        }
    }

    private func amount(_ name: String, _ gb: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 1) -> some View {
        LabeledContent(name) {
            HStack {
                Text("\(Int(gb.wrappedValue)) GB").monospacedDigit()
                Stepper(name, value: gb, in: range, step: step).labelsHidden()
            }
        }
    }
}
