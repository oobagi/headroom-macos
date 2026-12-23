import SwiftUI

@main
@MainActor
final class Headroom: Shell {
    private let model = Model(history: History(url: History.standard))
    private let alerts = Alerts()

    static func main() {
        let headroom = Headroom()
        run(headroom)
    }

    override var content: AnyView { AnyView(ContentView(model: model, updater: updater)) }
    override var options: AnyView { AnyView(HeadroomOptions()) }
    override var optionsSymbol: String { "chart.xyaxis.line" }
    override var quickActionName: String { "Opens Activity Monitor" }
    override func quickAction() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }
    override func willOpen() { model.open() }
    override func didClose() { model.close() }

    override func start() {
        model.onSample = { [weak self] in
            guard let self else { return }
            updateItem()
            alerts.update(swap: model.swap, biggest: model.biggest)
        }
        alerts.onOpen = { [weak self] in self?.openPanel() }
        alerts.start()
    }

    override func updateItem() {
        guard let button = item.button else { return }
        let settings = UserDefaults.standard
        let style = settings.string(forKey: HeadroomKey.menuStyle) ?? "both"
        let image = menuBarImage(model.history.series(seconds: 3600, buckets: 24, now: Date()))
        let badged = updater.release == nil ? image : Look.badged(image)
        button.image = style == "number" && updater.release == nil ? nil : badged
        // Kept short, because macOS hides items that don't fit beside the notch.
        let text = switch settings.string(forKey: HeadroomKey.menuValue) {
        case "cpu": String(format: "%.0f%%", model.cpu * 100)
        case "disk": String(format: "%.0fG", model.disk.free)
        default: String(format: "%.0fG", model.swap)
        }
        button.title = style == "chart" ? "" : text
    }
}
