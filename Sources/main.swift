import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = Monitor()
    private let popover = NSPopover()
    private var item: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)

        let host = NSHostingController(rootView: PanelView(monitor: monitor))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.delegate = self

        monitor.onUpdate = { [weak self] in self?.updateItem($0) }
        monitor.start()
    }

    // Relancer l'app alors qu'elle tourne déjà ouvre le panneau.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !popover.isShown { toggle() }
        return false
    }

    func popoverDidClose(_ notification: Notification) { monitor.panelOpen = false }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        monitor.panelOpen = true
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func updateItem(_ s: MemorySnapshot) {
        let percent = Int((s.usedFraction * 100).rounded())
        item.button?.image = gaugeImage(s)
        item.button?.title = " \(percent) %"
        item.button?.toolTip = "\(s.pressure.title) : \(formatBytes(s.available)) disponibles"
        item.button?.setAccessibilityLabel("Mémoire utilisée \(percent) %, \(s.pressure.title)")
    }
}

/// Petit anneau ; monochrome tant que tout va bien, colorée dès que macOS signale une tension.
@MainActor
func gaugeImage(_ s: MemorySnapshot) -> NSImage {
    let alert = s.pressure != .normal
    let tint = alert ? NSColor(s.pressure.color) : .black
    let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
        let center = NSPoint(x: rect.midX, y: rect.midY)
        func arc(_ fraction: Double) -> NSBezierPath {
            let p = NSBezierPath()
            p.appendArc(withCenter: center, radius: 6, startAngle: 90,
                        endAngle: 90 - 360 * max(0.01, min(0.999, fraction)), clockwise: true)
            p.lineWidth = 3
            return p
        }
        tint.withAlphaComponent(0.3).setStroke()
        arc(1).stroke()
        tint.setStroke()
        arc(s.usedFraction).stroke()
        return true
    }
    image.isTemplate = !alert
    return image
}

/// Aide au développement : dessine le panneau dans un PNG, sans capturer l'écran.
@MainActor
func renderPreview(to path: String, dark: Bool, pressure: Pressure?) {
    let monitor = Monitor()
    guard var now = MemoryReader.snapshot() else { exit(1) }
    if let pressure { now.pressure = pressure; now.swap = 3 << 30 }
    monitor.current = now
    monitor.history = (0..<60).map { i in
        var s = now
        s.date = now.date.addingTimeInterval(Double(i - 59) * 8)
        s.apps = UInt64(Double(now.apps) * (1 + 0.15 * sin(Double(i) / 6) * Double(59 - i) / 59))
        return s
    }
    monitor.apps = MemoryReader.usageByApp()
    let view = NSHostingView(rootView: PanelView(monitor: monitor))
    view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    view.frame = NSRect(origin: .zero, size: view.fittingSize)
    let win = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    win.contentView = view
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    try? gaugeImage(now).tiffRepresentation?.write(to: URL(fileURLWithPath: path + ".icone.tiff"))
}

@MainActor
func runApp() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let args = CommandLine.arguments
    if args.contains("--print") {
        if let s = MemoryReader.snapshot() {
            print("utilisée \(formatBytes(s.used)) / apps \(formatBytes(s.apps)) / macOS \(formatBytes(s.wired)) / compressée \(formatBytes(s.compressed)) / cache \(formatBytes(s.cache)) / libre \(formatBytes(s.free)) / swap \(formatBytes(s.swap)) / pression \(s.pressure)")
        }
        for a in MemoryReader.usageByApp().prefix(10) { print(formatBytes(a.bytes), a.name, "(\(a.processCount))") }
    } else if let i = args.firstIndex(of: "--preview"), args.count > i + 1 {
        renderPreview(to: args[i + 1], dark: args.contains("--dark"),
                      pressure: args.contains("--warning") ? .warning : nil)
    } else {
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

MainActor.assumeIsolated { runApp() }
