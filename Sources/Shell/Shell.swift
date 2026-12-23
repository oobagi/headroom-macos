// The Shell folder is identical in Mixy, Headroom and Cappuccino.
import Combine
import ServiceManagement
import SwiftUI

/// The menu bar item, panel, options menu and settings window. Each app subclasses this and fills in the blanks.
@MainActor
class Shell: NSObject, NSApplicationDelegate {
    let updater = Updater()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let panel = Panel()
    private var settings: SettingsWindow?
    private var observers: Set<AnyCancellable> = []

    // MARK: What each app fills in

    var content: AnyView { AnyView(EmptyView()) }
    /// The app's own settings tab.
    var options: AnyView { AnyView(EmptyView()) }
    var optionsSymbol: String { "slider.horizontal.3" }
    /// What an Option-click on the menu bar icon does, as shown in Settings.
    var quickActionName: String { "" }
    func quickAction() {}
    /// Sets the menu bar icon and text. Runs whenever a setting changes.
    func updateItem() {}
    func start() {}
    func willOpen() {}
    func didClose() {}
    func willQuit() {}

    // MARK: Menu bar item and panel

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { return }
        item.autosaveName = App.name
        button.wantsLayer = true
        button.layer?.cornerRadius = button.bounds.height / 2
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityLabel(App.name)
        start()
        panel.onClose = { [weak self] in self?.didClose() }
        panel.makeContent = { [weak self] in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(Themed(rebuilds: true) { self.content }.environment(\.shell, self))
        }
        Hotkey.shared.action = { [weak self] in self?.togglePanel() }
        settingsChanged()
        updater.$release.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.updateItem() }.store(in: &observers)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.settingsChanged() }.store(in: &observers)
    }

    private func settingsChanged() {
        panel.appearance = Look.appearance
        settings?.window?.appearance = Look.appearance
        Hotkey.shared.register(Shortcut.saved)
        updateItem()
    }

    /// Opening the app again shows the panel, even if macOS has hidden the menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { willQuit() }

    func togglePanel() { if panel.isVisible { panel.orderOut(nil) } else { openPanel() } }

    func openPanel() {
        guard let button = item.button, !panel.isVisible else { return }
        willOpen()
        panel.show(below: button)
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            panel.orderOut(nil)
            item.menu = menu()
            defer { item.menu = nil }
            button.performClick(nil)
        } else if event?.modifierFlags.contains(.option) == true {
            quickAction()
        } else {
            togglePanel()
        }
    }

    // MARK: Options menu

    func showMenu() { menu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            return entry
        }
        _ = add("Settings…", #selector(openSettings), key: ",")
        add(updater.checking ? "Checking…" : "Check for Updates…", #selector(checkUpdates))
            .isEnabled = !updater.installing && !updater.checking
        menu.addItem(.separator())
        add("Quit \(App.name)", #selector(quit), key: "q").isEnabled = !updater.installing
        return menu
    }

    @objc func openSettings() {
        panel.orderOut(nil)
        if settings == nil { settings = SettingsWindow(shell: self) { [weak self] in self?.settings = nil } }
        settings?.show()
    }

    @objc func checkUpdates() {
        panel.orderOut(nil)
        Task {
            do {
                try await updater.check()
                if let release = updater.release {
                    let alert = NSAlert()
                    alert.messageText = "\(App.name) \(release.version) is available"
                    alert.informativeText = "You’re using \(App.name) \(App.version)."
                    alert.addButton(withTitle: "Install and Restart")
                    alert.addButton(withTitle: "Later")
                    NSApp.activate()
                    if alert.runModal() == .alertFirstButtonReturn { updater.install() }
                } else {
                    message("\(App.name) is up to date", "You’re using \(App.name) \(App.version).")
                }
            } catch {
                message("Couldn’t check for updates", error.localizedDescription)
            }
        }
    }

    var launchesAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            let service = SMAppService.mainApp
            do {
                if !newValue {
                    try service.unregister()
                } else {
                    if service.status != .requiresApproval { try service.register() }
                    if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                }
            } catch {
                message("Couldn’t change Launch at Login", error.localizedDescription)
            }
        }
    }

    private func message(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    static func run(_ shell: Shell) {
        let app = NSApplication.shared
        app.delegate = shell
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(shell) {}
    }
}

/// Facts about this app, read from Info.plist.
enum App {
    static let name = info("CFBundleName") ?? "App"
    static let version = info("CFBundleShortVersionString") ?? "0"
    /// The GitHub repository that releases come from, like "oobagi/mixy-macos".
    static let repository = info("UpdateRepository") ?? ""
    static let page = URL(string: "https://github.com/\(repository)")!

    private static func info(_ key: String) -> String? { Bundle.main.object(forInfoDictionaryKey: key) as? String }
}

private struct ShellKey: EnvironmentKey { static let defaultValue: Shell? = nil }

extension EnvironmentValues {
    var shell: Shell? {
        get { self[ShellKey.self] }
        set { self[ShellKey.self] = newValue }
    }
}
