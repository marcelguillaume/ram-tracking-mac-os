import AppKit
import ServiceManagement

@MainActor
final class Monitor: ObservableObject {
    @Published var current = MemorySnapshot()
    @Published var history: [MemorySnapshot] = []
    @Published var apps: [AppUsage] = []
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?

    static let window: TimeInterval = 600
    var onUpdate: ((MemorySnapshot) -> Void)?
    /// Le détail par app n'est lu que quand le panneau est ouvert.
    var panelOpen = false { didSet { if panelOpen { refreshApps() } } }

    private var timer: Timer?
    private var readingApps = false

    func start() {
        tick()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        guard let s = MemoryReader.snapshot() else { return }
        current = s
        history.append(s)
        history.removeAll { s.date.timeIntervalSince($0.date) > Self.window }
        onUpdate?(s)
        if panelOpen { refreshApps() }
    }

    private func refreshApps() {
        guard !readingApps else { return }
        readingApps = true
        Task {
            let list = await Task.detached(priority: .userInitiated) { MemoryReader.usageByApp() }.value
            apps = list
            readingApps = false
        }
    }

    /// App que l'on peut quitter proprement depuis la liste.
    func quittable(_ usage: AppUsage) -> NSRunningApplication? {
        guard usage.bundlePath != nil else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            usage.pids.contains($0.processIdentifier)
                && $0.activationPolicy == .regular
                && $0.bundleURL?.path == usage.bundlePath
                && $0.bundleIdentifier != "com.apple.finder"
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        loginError = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "macOS a refusé : \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
