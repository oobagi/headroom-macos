import Darwin
import Foundation

let bytesPerGB = 1_073_741_824.0

/// How serious an amount of swap is.
enum Level: Int {
    case normal, high, critical

    /// Scaled to the Mac's memory: high at a bit over half of it, critical at a bit over all of it.
    static let automatic = levels(memoryGB: Double(ProcessInfo.processInfo.physicalMemory) / bytesPerGB)
    static func levels(memoryGB: Double) -> (high: Double, critical: Double) {
        ((memoryGB * 0.55).rounded(), (memoryGB * 1.1).rounded())
    }

    static var highGB: Double { custom(HeadroomKey.high) ?? automatic.high }
    static var criticalGB: Double { custom(HeadroomKey.critical) ?? automatic.critical }
    private static func custom(_ key: String) -> Double? {
        UserDefaults.standard.bool(forKey: HeadroomKey.customLevels) ? UserDefaults.standard.object(forKey: key) as? Double : nil
    }

    init(swapGB: Double) {
        self = swapGB >= Level.criticalGB ? .critical : swapGB >= Level.highGB ? .high : .normal
    }
}

/// macOS's own memory pressure rating (`kern.memorystatus_vm_pressure_level`).
enum Pressure: Int {
    case normal = 1, warning = 2, critical = 4
    var name: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}

struct Disk: Equatable {
    var free = 0.0, total = 0.0
}

enum System {
    static func swap() -> (used: Double, total: Double) {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return (0, 0) }
        return (Double(usage.xsu_used) / bytesPerGB, Double(usage.xsu_total) / bytesPerGB)
    }

    static func pressure() -> Pressure {
        Pressure(rawValue: Int(int("kern.memorystatus_vm_pressure_level"))) ?? .normal
    }

    static func disk() -> Disk {
        var fs = statfs()
        guard statfs("/System/Volumes/Data", &fs) == 0 else { return Disk() }
        let block = Double(fs.f_bsize)
        return Disk(free: Double(fs.f_bavail) * block / 1e9, total: Double(fs.f_blocks) * block / 1e9)
    }

    static func int(_ name: String) -> Int32 {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : 0
    }

    /// Busy and total ticks for each core.
    static func coreTicks() -> [(busy: UInt32, total: UInt32)] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(count)).map { core in
            let at = core * Int(CPU_STATE_MAX)
            let tick = { (state: Int32) in UInt32(bitPattern: info[at + Int(state)]) }
            let busy = tick(CPU_STATE_USER) &+ tick(CPU_STATE_SYSTEM) &+ tick(CPU_STATE_NICE)
            return (busy, busy &+ tick(CPU_STATE_IDLE))
        }
    }
}

/// Runs a command and returns its output, or nil if it failed. Never call on the main thread.
@discardableResult
func run(_ path: String, _ args: [String]) -> String? {
    let process = Process()
    let out = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.standardOutput = out
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    process.environment = env
    guard (try? process.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
}
