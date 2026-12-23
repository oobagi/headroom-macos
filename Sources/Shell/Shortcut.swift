import Carbon.HIToolbox
import SwiftUI

/// A system-wide key combination.
struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32
    var label: String

    static var saved: Shortcut? {
        UserDefaults.standard.data(forKey: Key.shortcut).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    /// Nil unless the event includes Command, Control or Option, or is a function key.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        let function = Self.functionKeys.firstIndex(of: Int(event.keyCode)).map { "F\($0 + 1)" }
        guard function != nil || !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        let parts: [(NSEvent.ModifierFlags, Int, String)] = [
            (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
        ]
        let held = parts.filter { flags.contains($0.0) }
        let names: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        ]
        guard let name = function ?? names[Int(event.keyCode)] ?? event.characters(byApplyingModifiers: [])?.uppercased(), !name.isEmpty else { return nil }
        key = UInt32(event.keyCode)
        modifiers = held.reduce(0) { $0 | UInt32($1.1) }
        label = held.map(\.2).joined() + name
    }
}

@MainActor
final class Hotkey {
    static let shared = Hotkey()
    var action: () -> Void = {}
    private var current: Shortcut?
    private var hotkey: EventHotKeyRef?

    private init() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { Hotkey.shared.action() }
            return noErr
        }, 1, &event, nil, nil)
    }

    func register(_ shortcut: Shortcut?) {
        guard shortcut != current else { return }
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = nil
        current = shortcut
        guard let shortcut else { return }
        RegisterEventHotKey(shortcut.key, shortcut.modifiers, EventHotKeyID(signature: 0x6D656E75, id: 1),
                            GetApplicationEventTarget(), 0, &hotkey)
    }
}

/// Click, then press the keys. Escape cancels.
struct ShortcutRecorder: View {
    @AppStorage(Key.shortcut) private var data = Data()
    @State private var monitor: Any?

    var body: some View {
        let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data)
        HStack(spacing: 6) {
            Button(monitor != nil ? "Press the keys…" : shortcut?.label ?? "Record Shortcut") { monitor == nil ? record() : finish() }
            if shortcut != nil, monitor == nil {
                Button { data = Data() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove shortcut").accessibilityLabel("Remove shortcut")
            }
        }
        .onDisappear(perform: finish)
    }

    private func record() {
        Hotkey.shared.register(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape { finish(); return nil }
            guard let shortcut = Shortcut(event), let encoded = try? JSONEncoder().encode(shortcut) else { NSSound.beep(); return nil }
            data = encoded
            finish()
            return nil
        }
    }

    private func finish() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        Hotkey.shared.register(Shortcut.saved)
    }
}
