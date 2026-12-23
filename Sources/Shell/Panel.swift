import SwiftUI

/// A borderless window that sits flush under the menu bar, with the same surface as a system menu.
/// Its content exists only while it is open, so a closed panel never redraws.
final class Panel: NSPanel {
    var makeContent: () -> AnyView = { AnyView(EmptyView()) }
    var onClose: () -> Void = {}
    private var host: NSView?
    private weak var button: NSStatusBarButton?
    private let backdrop = NSVisualEffectView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        backdrop.material = .menu
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.maskImage = Self.mask(radius: 15)
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 15
        backdrop.layer?.cornerCurve = .continuous
        backdrop.layer?.masksToBounds = true
        backdrop.layer?.borderWidth = 0.5
        backdrop.layer?.borderColor = NSColor.gray.withAlphaComponent(0.55).cgColor
        contentView = backdrop
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    /// Rounds the blur itself. Rounding only the layer leaves square corners behind it.
    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 4 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(Path(roundedRect: rect, cornerRadius: radius, style: .continuous).cgPath)
            context.fillPath()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius * 2, left: radius * 2, bottom: radius * 2, right: radius * 2)
        image.resizingMode = .stretch
        return image
    }

    private func addContent() -> NSView {
        let sized = makeContent().fixedSize()
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { [weak self] size in self?.resize(to: size) }
        let host = NSHostingView(rootView: sized)
        host.autoresizingMask = [.width, .height]
        host.frame = backdrop.bounds
        backdrop.addSubview(host)
        self.host = host
        return host
    }

    private func removeContent() {
        guard !isVisible else { return }
        host?.removeFromSuperview()
        host = nil
    }

    override var canBecomeKey: Bool { true }

    func show(below button: NSStatusBarButton) {
        let host = host ?? addContent()
        self.button = button
        resize(to: host.fittingSize)
        makeKeyAndOrderFront(nil)
        button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
    }

    private func resize(to size: CGSize) {
        guard let button else { return }
        // macOS moves items that don't fit beside the notch off screen. The panel then opens in the top right corner.
        let anchor = button.window?.screen == nil ? nil : button.window
        guard let screen = anchor?.screen ?? NSScreen.main else { return }
        let bounds = screen.frame
        let center = anchor?.frame.midX ?? bounds.maxX
        let x = min(max(center - size.width / 2, bounds.minX + 4), bounds.maxX - size.width - 4)
        let top = min(anchor?.frame.minY ?? bounds.maxY, screen.visibleFrame.maxY)
        setFrame(NSRect(x: x.rounded(), y: top - size.height, width: size.width, height: size.height), display: true)
        invalidateShadow()
    }

    override func orderOut(_ sender: Any?) {
        button?.layer?.backgroundColor = nil
        button = nil
        let wasVisible = isVisible
        super.orderOut(sender)
        guard wasVisible else { return }
        onClose()
        // Later, because the click that closed the panel may still be running inside it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.removeContent() }
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { orderOut(nil) }
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

/// The options button at the end of every panel's header.
struct OptionsButton: View {
    @Environment(\.shell) private var shell

    var body: some View {
        HStack {
            Divider().frame(height: 16)
            Button { shell?.showMenu() } label: { Image(systemName: "gearshape").frame(width: 20, height: 20).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help("\(App.name) options").accessibilityLabel("\(App.name) options")
        }
    }
}

/// Appears in the panel when a new version is out.
struct UpdateRow: View {
    @ObservedObject var updater: Updater

    var body: some View {
        if let release = updater.release {
            if updater.failed {
                Link("Update failed. Download manually ↗", destination: Release.page)
            } else {
                Button(action: updater.install) {
                    Label(updater.installing ? "Updating…" : "Update to \(release.version)", systemImage: "arrow.down.circle")
                }
                .disabled(updater.installing).help("Install and restart \(App.name)")
            }
        }
    }
}
