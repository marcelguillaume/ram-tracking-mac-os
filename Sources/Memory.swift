import AppKit
import Darwin

/// Photo de la mémoire à un instant donné, en octets.
struct MemorySnapshot {
    var date = Date()
    var total: UInt64 = 0
    var apps: UInt64 = 0        // mémoire des apps et processus
    var wired: UInt64 = 0       // réservée par macOS
    var compressed: UInt64 = 0
    var cache: UInt64 = 0       // récupérable à tout moment
    var swap: UInt64 = 0
    var pressure: Pressure = .normal

    // Même définition que « Mémoire utilisée » dans le Moniteur d'activité.
    var used: UInt64 { min(total, apps + wired + compressed) }
    var available: UInt64 { total - used }
    var free: UInt64 { available > cache ? available - cache : 0 }
    var usedFraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

/// Niveau calculé par macOS lui-même : c'est lui qui dit si le Mac manque de RAM.
enum Pressure: Int32 {
    case normal = 1, warning = 2, critical = 4
}

struct AppUsage: Identifiable {
    let id: String              // chemin du bundle, ou nom du processus
    let name: String
    let bundlePath: String?
    var bytes: UInt64
    var processCount: Int
    var pids: Set<pid_t>
}

enum MemoryReader {
    static func snapshot() -> MemorySnapshot? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let page = UInt64(getpagesize())
        let anonymous = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        var s = MemorySnapshot()
        s.total = ProcessInfo.processInfo.physicalMemory
        s.apps = (anonymous > purgeable ? anonymous - purgeable : 0) * page
        s.wired = UInt64(stats.wire_count) * page
        s.compressed = UInt64(stats.compressor_page_count) * page
        s.cache = (UInt64(stats.external_page_count) + purgeable) * page

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 { s.swap = swap.xsu_used }

        var level: Int32 = 1
        var levelSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelSize, nil, 0) == 0 {
            s.pressure = Pressure(rawValue: level) ?? .normal
        }
        return s
    }

    // Rattache un processus auxiliaire (onglet Safari, helper Chrome…) à son app.
    // Fonction non documentée : si elle disparaît, on se rabat sur le chemin.
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    private static let responsiblePid: ResponsibleFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(sym, to: ResponsibleFn.self)
    }()

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func outerBundle(_ path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// Mémoire par app (même mesure que la colonne « Mémoire » du Moniteur d'activité).
    static func usageByApp() -> [AppUsage] {
        let capacity = Int(proc_listallpids(nil, 0)) + 128
        var pids = [pid_t](repeating: 0, count: capacity)
        let n = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size)))
        guard n > 0 else { return [] }

        var groups: [String: AppUsage] = [:]
        for pid in pids.prefix(n) where pid > 0 {
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            // Les processus d'autres utilisateurs (root) sont refusés par macOS.
            guard ok == 0, let own = path(of: pid) else { continue }

            var bundle = outerBundle(own)
            if let fn = responsiblePid {
                let parent = fn(pid)
                if parent > 0, parent != pid, let p = path(of: parent), let b = outerBundle(p) { bundle = b }
            }
            let key = bundle ?? own
            let name = ((key as NSString).lastPathComponent as NSString)
            let label = bundle == nil ? name as String : name.deletingPathExtension
            var g = groups[key] ?? AppUsage(id: key, name: label, bundlePath: bundle,
                                            bytes: 0, processCount: 0, pids: [])
            g.bytes += info.ri_phys_footprint
            g.processCount += 1
            g.pids.insert(pid)
            groups[key] = g
        }
        return groups.values.sorted { $0.bytes > $1.bytes }
    }
}

func formatBytes(_ bytes: UInt64) -> String {
    let gb = Double(bytes) / 1_073_741_824
    let fr = Locale(identifier: "fr_FR")
    if gb >= 1 { return String(format: "%.1f Go", locale: fr, gb) }
    return String(format: "%.0f Mo", locale: fr, Double(bytes) / 1_048_576)
}
