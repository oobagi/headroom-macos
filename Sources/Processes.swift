import AppKit
import Darwin

/// What a Stop button acts on.
enum Stop: Equatable {
    case containers([String])
    case simulator(String)
    case emulator(pid_t)
}

/// One tile inside a group: a process, or several with the same name.
struct Part: Identifiable, Equatable {
    var id: String
    var name: String
    var bytes: Double
    var count = 1
    var stop: Stop?
}

/// Every process belonging to one app.
struct Group: Identifiable, Equatable {
    enum Kind { case app, docker, simulators, emulator, system, tool, other }
    var id: String { name }
    var name: String
    var kind: Kind
    var bundle: String?
    var bytes = 0.0
    var cpu = 0.0
    var parts: [Part] = []
}

/// Lists running processes and sorts them into groups. Used from one background queue only.
final class ProcessScanner: @unchecked Sendable {
    private struct Info {
        var path: String
        var group: String
        var kind: Group.Kind
        var bundle: String?
        var part: String
        var stop: Stop?
    }

    private struct Key: Hashable { var pid: pid_t; var start: UInt64 }

    private var infos: [Key: Info] = [:]
    private var cpuTimes: [Key: UInt64] = [:]
    private var lastScan: UInt64 = 0
    private var topMemory: [pid_t: Double] = [:]
    private let cores = Double(ProcessInfo.processInfo.activeProcessorCount)

    private typealias Responsible = @convention(c) (pid_t) -> pid_t
    private let responsible: Responsible? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: Responsible.self) }

    func scan() -> [Group] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let now = mach_absolute_time()
        let elapsed = Double(now - lastScan)
        var groups: [String: Group] = [:]
        var parts: [String: [String: Part]] = [:]
        var nextInfos: [Key: Info] = [:]
        var nextTimes: [Key: UInt64] = [:]
        var hidden = 0.0

        for pid in pids.prefix(max(0, count)) where pid > 0 {
            var usage = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard result == 0 else {
                hidden += topMemory[pid] ?? 0
                continue
            }
            let key = Key(pid: pid, start: usage.ri_proc_start_abstime)
            let info = infos[key] ?? describe(pid)
            nextInfos[key] = info
            let time = usage.ri_user_time + usage.ri_system_time
            nextTimes[key] = time
            let bytes = Double(usage.ri_phys_footprint)

            var group = groups[info.group] ?? Group(name: info.group, kind: info.kind, bundle: info.bundle)
            group.bytes += bytes
            if let before = cpuTimes[key], time > before, lastScan > 0 {
                group.cpu += Double(time - before) / elapsed / cores
            }
            groups[info.group] = group

            var part = parts[info.group]?[info.part] ?? Part(id: info.group + "/" + info.part, name: info.part, bytes: 0, count: 0)
            part.bytes += bytes
            part.count += 1
            if let stop = info.stop { part.stop = stop }
            parts[info.group, default: [:]][info.part] = part
        }
        infos = nextInfos
        cpuTimes = nextTimes
        lastScan = now

        if hidden > 0 {
            groups["macOS", default: Group(name: "macOS", kind: .system)].bytes += hidden
            parts["macOS", default: [:]]["System services"] = Part(id: "macOS/System services", name: "System services", bytes: hidden)
        }
        for name in groups.keys {
            groups[name]?.parts = (parts[name] ?? [:]).values.sorted { $0.bytes > $1.bytes }
        }
        return groups.values.sorted { $0.bytes > $1.bytes }
    }

    func use(topMemory: [pid_t: Double]) { self.topMemory = topMemory }

    /// macOS hides other users' processes (like WindowServer) from apps, but `top` may read them. Takes seconds on a busy Mac.
    static func readTop() -> [pid_t: Double] {
        var memory: [pid_t: Double] = [:]
        for line in (run("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"]) ?? "").split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count == 2, let pid = pid_t(fields[0]), pid > 0 else { continue }
            let text = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
            let scale = text.hasSuffix("G") ? bytesPerGB : text.hasSuffix("M") ? 1_048_576 : text.hasSuffix("K") ? 1024 : 1
            memory[pid] = (Double(text.filter { $0.isNumber || $0 == "." }) ?? 0) * scale
        }
        return memory
    }

    private func describe(_ pid: pid_t) -> Info {
        let path = path(of: pid)
        let name = (path as NSString).lastPathComponent

        if let device = simulator(for: pid, path: path) {
            return Info(path: path, group: "Simulators", kind: .simulators, bundle: deviceHub, part: device.name,
                        stop: device.udid.map(Stop.simulator))
        }
        if name == "com.apple.Virtualization.VirtualMachine" || ["limactl", "colima", "docker"].contains(name) {
            return Info(path: path, group: "Docker", kind: .docker, part: "Virtual machine")
        }
        if name.hasPrefix("qemu-system") {
            let args = arguments(of: pid)
            let avd = args.firstIndex(of: "-avd").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
                ?? args.first { $0.hasPrefix("@") }.map { String($0.dropFirst()) }
            return Info(path: path, group: "Android Emulator", kind: .emulator, bundle: existing("/Applications/Android Studio.app"),
                        part: avd?.replacingOccurrences(of: "_", with: " ") ?? "Emulator", stop: .emulator(pid))
        }
        if path.contains("/claude/versions/") || name == "claude" {
            return Info(path: path, group: "Claude Code", kind: .tool, bundle: existing("/Applications/Claude.app"), part: project(of: pid))
        }
        if name == "codex" {
            return Info(path: path, group: "Codex", kind: .tool, bundle: existing("/Applications/ChatGPT.app"), part: project(of: pid))
        }
        if name.lowercased().hasPrefix("python"), !path.contains("/Blender.app/") {
            return Info(path: path, group: "Python", kind: .tool, part: project(of: pid))
        }
        // Web pages run in shared system processes; count them under the app that opened them.
        let owner = path.contains("com.apple.WebKit") ? responsible.map { self.path(of: $0(pid)) } ?? path : path
        if let bundle = appBundle(in: owner) {
            let app = ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
            // "Google Chrome" is shown as "Chrome", and "Code (Nightly)" as "Code".
            let short = app.replacingOccurrences(of: "Google ", with: "").replacingOccurrences(of: #" \(.*\)$"#, with: "", options: .regularExpression)
            return Info(path: path, group: short, kind: .app, bundle: bundle, part: label(name, app: app))
        }
        if ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains(where: path.hasPrefix) || path.isEmpty {
            return Info(path: path, group: "macOS", kind: .system, part: path.isEmpty ? "System services" : name)
        }
        let tools = ["node": "Node", "java": "Java", "bun": "Bun", "deno": "Deno", "ruby": "Ruby", "dotnet": ".NET"]
        return Info(path: path, group: tools[name] ?? name, kind: .tool, part: project(of: pid))
    }

    private let deviceHub = "/Applications/Xcode.app/Contents/Applications/DeviceHub.app"

    private func existing(_ path: String) -> String? { FileManager.default.fileExists(atPath: path) ? path : nil }

    private func path(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, 4096) > 0 ? String(cString: buffer) : ""
    }

    private func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        return proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size ? pid_t(info.pbsi_ppid) : 0
    }

    private func simulator(for pid: pid_t, path: String) -> (name: String, udid: String?)? {
        if path.hasPrefix(deviceHub) || path.contains("/Simulator.app/") || path.hasSuffix("/SimulatorTrampoline") {
            return ("Device Hub", nil)
        }
        guard path.contains("CoreSimulator") || path.contains("simruntime") || path.contains("RuntimeRoot") || path.hasSuffix("/launchd_sim") else { return nil }
        var at = pid
        for _ in 0..<12 where at > 1 {
            if self.path(of: at).hasSuffix("/launchd_sim") {
                let marker = "/CoreSimulator/Devices/"
                guard let argument = arguments(of: at).first(where: { $0.contains(marker) }),
                      let range = argument.range(of: marker) else { break }
                let root = argument[..<range.upperBound]
                let udid = String(argument[range.upperBound...].prefix(36))
                let plist = NSDictionary(contentsOfFile: root + udid + "/device.plist")
                return (plist?["name"] as? String ?? "Simulator", udid)
            }
            at = parent(of: at)
        }
        return ("Shared services", nil)
    }

    /// The outermost app bundle in a path, ignoring apps that are part of macOS itself.
    private func appBundle(in path: String) -> String? {
        guard !path.hasPrefix("/System/Library/"), !path.hasPrefix("/usr/"), let end = path.range(of: ".app/") else { return nil }
        return String(path[..<end.lowerBound]) + ".app"
    }

    private func label(_ executable: String, app: String) -> String {
        if executable == app { return "Main" }
        if executable.hasPrefix("com.apple.WebKit.") { return executable == "com.apple.WebKit.WebContent" ? "Web pages" : String(executable.dropFirst(17)) }
        // "Google Chrome Helper (Renderer)" becomes "Renderer".
        guard let helper = executable.range(of: " Helper") else { return executable }
        let detail = executable[helper.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ()"))
        let role = detail.split(separator: " ").last.map(String.init) ?? ""
        return ["Renderer", "GPU", "Plugin", "Alerts"].contains(role) ? role : "Helper"
    }

    /// The project a command-line tool is running in: its Git repository, or else its folder.
    private func project(of pid: pid_t) -> String {
        guard let folder = workingDirectory(of: pid) else { return "Unknown" }
        if folder == NSHomeDirectory() { return "Home" }
        if folder == "/" { return "System" }
        return repository(containing: folder) ?? (folder as NSString).lastPathComponent
    }
}

/// The name of the Git repository a folder is in. A worktree counts as its main repository.
func repository(containing folder: String) -> String? {
    var url = URL(fileURLWithPath: folder)
    while url.path != "/", url.path != NSHomeDirectory() {
        let git = url.appendingPathComponent(".git")
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: git.path, isDirectory: &isFolder) {
            if !isFolder.boolValue, let text = try? String(contentsOf: git, encoding: .utf8), let end = text.range(of: "/.git/worktrees/") {
                return (String(text[..<end.lowerBound]) as NSString).lastPathComponent
            }
            return url.lastPathComponent
        }
        url.deleteLastPathComponent()
    }
    return nil
}

func arguments(of pid: pid_t) -> [String] {
    var mib = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
    var data = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &data, &size, nil, 0) == 0 else { return [] }
    let count = data.withUnsafeBytes { Int($0.load(as: Int32.self)) }
    // Layout: argument count, executable path, then the arguments, each ending in a zero byte.
    return data[4..<size].split(separator: 0).dropFirst().prefix(count).map { String(decoding: $0, as: UTF8.self) }
}

/// The folder a process is running in.
func workingDirectory(of pid: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
}

/// Running containers added up per Compose project.
func dockerParts() -> [Part] {
    guard let docker = ["/opt/homebrew/bin/docker", "/usr/local/bin/docker"].first(where: FileManager.default.isExecutableFile),
          let list = run(docker, ["ps", "--no-trunc", "--format", "{{.ID}}\t{{.Label \"com.docker.compose.project\"}}\t{{.Names}}"]),
          let stats = run(docker, ["stats", "--no-stream", "--no-trunc", "--format", "{{.ID}}\t{{.MemUsage}}"]) else { return [] }
    var memory: [Substring: Double] = [:]
    for line in stats.split(separator: "\n") {
        let fields = line.split(separator: "\t")
        guard fields.count == 2, let used = fields[1].split(separator: "/").first else { continue }
        let scale = used.contains("GiB") ? bytesPerGB : used.contains("MiB") ? 1_048_576 : used.contains("KiB") ? 1024 : 1
        memory[fields[0]] = (Double(used.filter { $0.isNumber || $0 == "." }) ?? 0) * scale
    }
    var stacks: [String: (bytes: Double, ids: [String])] = [:]
    for line in list.split(separator: "\n") {
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard fields.count == 3 else { continue }
        let name = String(fields[1].isEmpty ? fields[2] : fields[1])
        stacks[name, default: (0, [])].bytes += memory[fields[0]] ?? 0
        stacks[name]?.ids.append(String(fields[0]))
    }
    return stacks.map { Part(id: "Docker/" + $0.key, name: $0.key, bytes: $0.value.bytes, count: $0.value.ids.count, stop: .containers($0.value.ids)) }
        .sorted { $0.bytes > $1.bytes }
}

/// Returns whether everything stopped. Never call on the main thread.
func perform(_ stops: [Stop]) -> Bool {
    var worked = true
    let containers = stops.flatMap { if case .containers(let ids) = $0 { ids } else { [String]() } }
    if !containers.isEmpty {
        worked = run("/usr/bin/env", ["docker", "stop"] + containers) != nil
        if let command = UserDefaults.standard.string(forKey: HeadroomKey.afterStop), !command.isEmpty { run("/bin/zsh", ["-c", command]) }
    }
    for stop in stops {
        switch stop {
        case .containers: break
        case .simulator(let udid): worked = run("/usr/bin/xcrun", ["simctl", "shutdown", udid]) != nil && worked
        case .emulator(let pid):
            var buffer = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &buffer, 4096) > 0, String(cString: buffer).contains("qemu-system") else { continue }
            worked = kill(pid, SIGTERM) == 0 && worked
        }
    }
    return worked
}
