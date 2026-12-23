import SwiftUI

/// Built when it opens and let go when it closes.
@MainActor
final class SettingsWindow: NSWindowController, NSWindowDelegate {
    private var onClose: () -> Void = {}

    convenience init(shell: Shell, onClose: @escaping () -> Void) {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func add(_ title: String, _ symbol: String, _ content: some View) {
            let form = Themed { Form { content }.formStyle(.grouped).scrollDisabled(true) }
                .environment(\.shell, shell).frame(width: 480).fixedSize(horizontal: false, vertical: true)
            let host = NSHostingController(rootView: form)
            host.sizingOptions = .preferredContentSize
            host.title = title
            let tab = NSTabViewItem(viewController: host)
            tab.label = title
            tab.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(tab)
        }
        add(App.name, shell.optionsSymbol, shell.options)
        add("General", "gearshape", GeneralSettings(shell: shell))
        add("About", "info.circle", AboutSettings(updater: shell.updater))
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.appearance = Look.appearance
        self.init(window: window)
        self.onClose = onClose
        window.delegate = self
    }

    func windowWillClose(_ notification: Notification) { DispatchQueue.main.async { [onClose] in onClose() } }

    func show() {
        guard let window else { return }
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

private struct GeneralSettings: View {
    let shell: Shell
    @AppStorage(Key.appearance) private var appearance = "system"
    @AppStorage(Key.autoUpdate) private var autoUpdate = true
    @State private var login = false

    var body: some View {
        Section {
            Toggle("Launch at Login", isOn: Binding(get: { login }, set: { shell.launchesAtLogin = $0; login = shell.launchesAtLogin }))
            Toggle("Check for updates every day", isOn: $autoUpdate)
        }
        .onAppear { login = shell.launchesAtLogin }
        Section {
            Picker("Appearance", selection: $appearance) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            LabeledContent("Color") { ColorChoice() }
        }
        Section {
            LabeledContent("Open the panel") { ShortcutRecorder() }
            LabeledContent("Option-click the icon", value: shell.quickActionName)
        }
    }
}

/// The app's own color, eight others, or any color at all.
private struct ColorChoice: View {
    @AppStorage(Key.color) private var chosen = ""

    var body: some View {
        HStack(spacing: 7) {
            swatch("Default", "", Mark.color)
            ForEach(Look.colors, id: \.hex) { swatch($0.name, $0.hex, NSColor(hex: $0.hex) ?? .gray) }
            ColorPicker("Custom color", selection: Binding(
                get: { Color(nsColor: NSColor(hex: chosen) ?? Mark.color) },
                set: { chosen = NSColor($0).hex }), supportsOpacity: false)
                .labelsHidden().padding(.leading, 3)
        }
    }

    private func swatch(_ name: String, _ hex: String, _ color: NSColor) -> some View {
        Button { chosen = hex } label: {
            Circle().fill(Color(nsColor: color)).frame(width: 18, height: 18)
                .overlay { if chosen == hex { Circle().fill(.white).frame(width: 7, height: 7) } }
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
        .accessibilityAddTraits(chosen == hex ? .isSelected : [])
    }
}

private struct AboutSettings: View {
    @ObservedObject var updater: Updater
    @Environment(\.shell) private var shell

    private let family = [
        ("Mixy", "A volume slider for every app", "mixy-macos"),
        ("Headroom", "See what’s slowing your Mac down", "headroom-macos"),
        ("Cappuccino", "Keep your Mac awake", "cappuccino-macos"),
    ]

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(App.name).font(.title2.weight(.semibold))
                    Text("Version \(App.version)").foregroundStyle(.secondary)
                }
                Spacer()
                Button(updater.installing ? "Updating…" : updater.release.map { "Update to \($0.version)" } ?? "Check for Updates") {
                    if updater.release == nil { shell?.checkUpdates() } else { updater.install() }
                }
                .disabled(updater.installing || updater.checking)
            }
            LabeledContent("Source code") { Link("GitHub", destination: App.page) }
        }
        Section("More menu bar apps") {
            ForEach(family.filter { $0.0 != App.name }, id: \.0) { name, detail, repository in
                LabeledContent {
                    Link("View", destination: URL(string: "https://github.com/oobagi/\(repository)")!)
                } label: {
                    Text(name)
                    Text(detail)
                }
            }
        }
    }
}
