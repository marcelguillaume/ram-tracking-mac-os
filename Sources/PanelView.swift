import SwiftUI

private func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
    func c(_ h: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255,
                blue: CGFloat(h & 255) / 255, alpha: 1)
    }
    return Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(dark) : c(light)
    })
}

enum Palette {
    static let surface = dynamic(0xffffff, 0x191919)
    static let ink = dynamic(0x191919, 0xefefef)
    static let ink2 = dynamic(0x666666, 0x9c9c9c)
    static let grid = dynamic(0xe7e7e7, 0x303030)
    static let apps = dynamic(0x257de0, 0x338ced)
    static let system = dynamic(0xf47230, 0xe76624)
    static let compressed = dynamic(0x00b894, 0x00a888)
    static let cache = dynamic(0xc2c2c2, 0x5c5c5c)
}

extension Pressure {
    var title: String {
        switch self {
        case .normal: return "Tout va bien"
        case .warning: return "Ça commence à serrer"
        case .critical: return "Mémoire saturée"
        }
    }
    var advice: String {
        switch self {
        case .normal: return "Ton Mac a toute la mémoire qu’il lui faut."
        case .warning: return "Si ça ralentit, ferme une app gourmande."
        case .critical: return "Quitte une des apps en tête de liste."
        }
    }
    var symbol: String {
        switch self {
        case .normal: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "exclamationmark.octagon.fill"
        }
    }
    var color: Color {
        switch self {
        case .normal: return dynamic(0x0aac23, 0x0aac23)
        case .warning: return dynamic(0xfbb315, 0xfbb315)
        case .critical: return dynamic(0xdc3c3d, 0xdc3c3d)
        }
    }
}

struct PanelView: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            composition
            HistoryChart(history: monitor.history)
            appList
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 340)
        .foregroundStyle(Palette.ink)
        .background(Palette.surface)
    }

    private var header: some View {
        let s = monitor.current
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: s.pressure.symbol).foregroundStyle(s.pressure.color)
                Text(s.pressure.title).font(.headline)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formatBytes(s.available)).font(.system(size: 32, weight: .semibold)).monospacedDigit()
                Text("disponibles sur \(s.total / 1_073_741_824) Go").foregroundStyle(Palette.ink2)
            }
            Text(s.pressure.advice).font(.callout).foregroundStyle(Palette.ink2)
        }
    }

    private struct Part: Identifiable {
        let id: String, bytes: UInt64, color: Color, help: String
    }

    private var composition: some View {
        let s = monitor.current
        let parts = [
            Part(id: "Apps", bytes: s.apps, color: Palette.apps, help: "Utilisée par tes apps et les processus en cours"),
            Part(id: "macOS", bytes: s.wired, color: Palette.system, help: "Réservée par le système, non libérable"),
            Part(id: "Compressée", bytes: s.compressed, color: Palette.compressed, help: "Données peu utilisées, tassées pour gagner de la place"),
            Part(id: "Cache", bytes: s.cache, color: Palette.cache, help: "Gardé pour aller plus vite, rendu dès qu’une app en a besoin"),
            Part(id: "Libre", bytes: s.free, color: Palette.grid, help: "Pas utilisée du tout"),
        ]
        let sum = max(1, Double(parts.reduce(0) { $0 + $1.bytes }))
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let width = geo.size.width - CGFloat(parts.count - 1) * 2
                HStack(spacing: 2) {
                    ForEach(parts) { p in
                        Rectangle().fill(p.color)
                            .frame(width: max(0, width * Double(p.bytes) / sum))
                            .help("\(p.id) : \(formatBytes(p.bytes)). \(p.help)")
                    }
                }
            }
            .frame(height: 14)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3),
                      alignment: .leading, spacing: 6) {
                ForEach(parts) { p in legend(p.id, p.bytes, p.color, p.help) }
                if s.swap > 0 {
                    legend("Sur le disque", s.swap, .clear, "Swap : mémoire déplacée sur le disque, plus lente")
                }
            }
        }
    }

    private func legend(_ name: String, _ bytes: UInt64, _ color: Color, _ help: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8).padding(.top, 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.caption).foregroundStyle(Palette.ink2)
                Text(formatBytes(bytes)).font(.caption.weight(.medium)).monospacedDigit()
            }
        }
        .help(help)
    }

    private var appList: some View {
        let top = Array(monitor.apps.prefix(6))
        let biggest = max(1, top.first?.bytes ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Les plus gourmandes").font(.subheadline.weight(.semibold))
            if top.isEmpty {
                Text("Lecture en cours…").font(.caption).foregroundStyle(Palette.ink2)
            }
            ForEach(top) { app in
                AppRow(app: app, fraction: Double(app.bytes) / Double(biggest),
                       running: monitor.quittable(app))
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Ouvrir au démarrage", isOn: Binding(
                    get: { monitor.launchAtLogin }, set: { monitor.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Fermer l’outil") { NSApp.terminate(nil) }
            }
            .font(.callout)
            if let e = monitor.loginError {
                Text(e).font(.caption).foregroundStyle(Palette.ink2)
            }
        }
    }
}

// Objets d'état plutôt que @State : cette macro exige Xcode complet,
// alors que l'app se compile avec les seuls outils en ligne de commande.
final class RowState: ObservableObject {
    @Published var hovering = false
    @Published var confirming = false
}
final class ChartState: ObservableObject {
    @Published var hoverX: CGFloat?
}

struct AppRow: View {
    let app: AppUsage
    let fraction: Double
    let running: NSRunningApplication?
    @StateObject private var ui = RowState()

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let p = app.bundlePath {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable()
                } else {
                    Image(systemName: "gearshape").foregroundStyle(Palette.ink2)
                }
            }
            .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.callout).lineLimit(1).truncationMode(.middle)
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 2).fill(Palette.apps)
                        .frame(width: max(3, geo.size.width * fraction))
                }
                .frame(height: 4)
            }
            Group {
                if ui.hovering, let running {
                    Button(ui.confirming ? "Sûr ?" : "Quitter") {
                        if ui.confirming { running.terminate(); ui.confirming = false } else { ui.confirming = true }
                    }
                    .controlSize(.small)
                } else {
                    Text(formatBytes(app.bytes)).font(.callout).monospacedDigit()
                }
            }
            .frame(width: 66, height: 22, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onHover { ui.hovering = $0; if !$0 { ui.confirming = false } }
        .help("\(app.name) : \(formatBytes(app.bytes)), \(app.processCount) processus")
    }
}

/// Mémoire utilisée sur les 10 dernières minutes, échelle fixe 0–100 %.
struct HistoryChart: View {
    let history: [MemorySnapshot]
    @StateObject private var ui = ChartState()

    var body: some View {
        let end = history.last?.date ?? Date()
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Utilisation, 10 dernières minutes").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int(((history.last?.usedFraction ?? 0) * 100).rounded())) %")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            GeometryReader { geo in
                let size = geo.size
                let pts = history.map { point($0, end, size) }
                ZStack(alignment: .topLeading) {
                    ForEach([0.0, 0.5, 1.0], id: \.self) { f in
                        Rectangle().fill(Palette.grid).frame(height: 1).offset(y: (size.height - 1) * f)
                    }
                    if let first = pts.first, let last = pts.last {
                        Path { p in
                            p.move(to: CGPoint(x: first.x, y: size.height))
                            pts.forEach { p.addLine(to: $0) }
                            p.addLine(to: CGPoint(x: last.x, y: size.height))
                        }.fill(Palette.apps.opacity(0.14))
                        Path { p in p.addLines(pts) }
                            .stroke(Palette.apps, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        Circle().fill(Palette.apps).frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Palette.surface, lineWidth: 2))
                            .position(last)
                    }
                    if let x = ui.hoverX, let s = nearest(x, end, size) {
                        let p = point(s, end, size)
                        Rectangle().fill(Palette.ink2).frame(width: 1, height: size.height).offset(x: p.x)
                        Text("\(s.date.formatted(date: .omitted, time: .standard)) · \(formatBytes(s.used))")
                            .font(.caption).monospacedDigit().padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.grid))
                            .fixedSize()
                            .position(x: min(max(p.x, 66), size.width - 66), y: 12)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let l) = phase { ui.hoverX = l.x } else { ui.hoverX = nil }
                }
            }
            .frame(height: 64)
            HStack {
                Text("il y a 10 min"); Spacer(); Text("maintenant")
            }
            .font(.caption).foregroundStyle(Palette.ink2)
        }
    }

    private func point(_ s: MemorySnapshot, _ end: Date, _ size: CGSize) -> CGPoint {
        let age = end.timeIntervalSince(s.date) / Monitor.window
        return CGPoint(x: (size.width - 4) * (1 - age), y: size.height * (1 - s.usedFraction))
    }

    private func nearest(_ x: CGFloat, _ end: Date, _ size: CGSize) -> MemorySnapshot? {
        history.min { abs(point($0, end, size).x - x) < abs(point($1, end, size).x - x) }
    }
}
