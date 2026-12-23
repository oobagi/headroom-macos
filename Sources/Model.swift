import AppKit
import Observation

enum Span: String, CaseIterable {
    case hour = "1H", day = "24H"
    var seconds: TimeInterval { self == .hour ? 3600 : 86400 }
}

@MainActor @Observable
final class Model {
    private(set) var swap = 0.0
    private(set) var swapFiles = 0.0
    private(set) var pressure = Pressure.normal
    private(set) var disk = Disk()
    private(set) var cpu = 0.0
    private(set) var groups: [Group] = []
    private(set) var busiest: [Group] = []
    private(set) var containers: [Part] = []
    private(set) var series = Series()
    private(set) var stopping: Set<String> = []
    private(set) var failure: String?
    var span = Span(rawValue: UserDefaults.standard.string(forKey: HeadroomKey.span) ?? "") ?? .hour {
        didSet { UserDefaults.standard.set(span.rawValue, forKey: HeadroomKey.span); rebuildSeries() }
    }
    var openGroup: String? { didSet { failure = nil; refreshContainers() } }
    /// Holds the tiles still while the pointer is over them, so a click never lands on the wrong one.
    @ObservationIgnored var hoveringTiles = false
    @ObservationIgnored var onSample: () -> Void = {}

    @ObservationIgnored let history: History
    @ObservationIgnored private let scanner = ProcessScanner()
    @ObservationIgnored private let queue = DispatchQueue(label: "headroom.scan", qos: .userInitiated)
    @ObservationIgnored private var ticks: [(busy: UInt32, total: UInt32)] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var liveTimer: Timer?
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var loadingContainers = false
    @ObservationIgnored private var tilesAt = Date.distantPast
    @ObservationIgnored private var scannedAt = Date.distantPast
    @ObservationIgnored private var stoppedAt = Date.distantPast
    @ObservationIgnored private var topAt = Date.distantPast
    @ObservationIgnored private var containersAt = Date.distantPast

    init(history: History) {
        self.history = history
        ticks = System.coreTicks()
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer?.tolerance = 1
    }

    var biggest: Group? { groups.first { $0.kind != .system && $0.kind != .other } }

    /// Processes are read every 2 seconds while the window is open, and once a minute while swap is critical so the alert can name the biggest user.
    func open() {
        tilesAt = .distantPast
        rebuildSeries()
        live()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.live() }
        liveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.live() }
        }
    }

    func close() {
        liveTimer?.invalidate()
        liveTimer = nil
        openGroup = nil
        hoveringTiles = false
    }

    private func sample() {
        readMemory()
        if liveTimer == nil { readCPU() }
        history.add(Sample(time: Date(), swap: swap, pressure: pressure))
        if liveTimer != nil { rebuildSeries() } else if Level(swapGB: swap) == .critical, Date().timeIntervalSince(scannedAt) > 55 { scan() }
        onSample()
    }

    private func readMemory() {
        let now = System.swap()
        swap = now.used
        swapFiles = now.total
        pressure = System.pressure()
        disk = System.disk()
    }

    private func rebuildSeries() {
        series = history.series(seconds: span.seconds, buckets: 160, now: Date())
    }

    private func live() {
        readMemory()
        readCPU()
        if Date().timeIntervalSince(topAt) > 30 {
            topAt = Date()
            DispatchQueue.global(qos: .utility).async { [scanner, queue] in
                let memory = ProcessScanner.readTop()
                if !memory.isEmpty { queue.async { scanner.use(topMemory: memory) } }
            }
        }
        scan()
        if Date().timeIntervalSince(containersAt) > (openGroup == nil ? 60 : 10) { refreshContainers() }
    }

    /// CPU use since the last reading.
    private func readCPU() {
        let next = System.coreTicks()
        if next.count == ticks.count {
            let loads = zip(ticks, next).map { before, after in
                let total = after.total &- before.total
                return total > 0 ? min(1, Double(after.busy &- before.busy) / Double(total)) : 0
            }
            cpu = loads.reduce(0, +) / Double(max(1, loads.count))
        }
        ticks = next
    }

    private func scan() {
        guard !scanning else { return }
        scanning = true
        scannedAt = Date()
        queue.async { [weak self, scanner] in
            let result = scanner.scan()
            DispatchQueue.main.async { self?.apply(result) }
        }
    }

    private func apply(_ result: [Group]) {
        scanning = false
        busiest = Array(result.filter { $0.cpu >= 0.005 }.sorted { $0.cpu > $1.cpu }.prefix(3))
        guard groups.isEmpty || (!hoveringTiles && Date().timeIntervalSince(tilesAt) > 5) else { return }
        tilesAt = Date()
        // Small command-line tools share one tile; anything with a Stop button always gets its own.
        let total = result.reduce(0) { $0 + $1.bytes }
        var shown: [Group] = []
        var rest = Group(name: "Other", kind: .other)
        for group in result {
            let canStop = [.docker, .simulators, .emulator].contains(group.kind)
            if canStop || (shown.count < 12 && group.bytes > total * 0.012) {
                shown.append(group)
            } else {
                rest.bytes += group.bytes
                rest.parts.append(Part(id: "Other/" + group.name, name: group.name, bytes: group.bytes))
            }
        }
        if rest.bytes > 0 { shown.append(rest) }
        groups = shown.sorted { $0.bytes > $1.bytes }
        if let openGroup, !groups.contains(where: { $0.name == openGroup }) { self.openGroup = nil }
    }

    private func refreshContainers() {
        guard groups.contains(where: { $0.kind == .docker }), !loadingContainers else { return }
        loadingContainers = true
        let started = Date()
        containersAt = started
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let parts = dockerParts()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                loadingContainers = false
                // A list read before something was stopped would bring it back.
                if started < stoppedAt { refreshContainers() } else { containers = parts }
            }
        }
    }

    func parts(of group: Group) -> [Part] {
        guard group.kind == .docker, !containers.isEmpty else { return group.parts }
        let used = containers.reduce(0) { $0 + $1.bytes }
        let machine = Part(id: "Docker/Virtual machine", name: "Virtual machine", bytes: max(0, group.bytes - used))
        return (containers + [machine]).sorted { $0.bytes > $1.bytes }
    }

    func stop(_ parts: [Part]) {
        let stops = parts.compactMap(\.stop)
        let ids = Set(parts.map(\.id))
        guard !stops.isEmpty else { return }
        failure = nil
        stopping.formUnion(ids)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let worked = perform(stops)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                stopping.subtract(ids)
                stoppedAt = Date()
                if !worked { failure = "Couldn't stop " + (parts.count == 1 ? parts[0].name : "everything") }
                containers.removeAll { worked && ids.contains($0.id) }
                tilesAt = .distantPast
                hoveringTiles = false
                refreshContainers()
                live()
            }
        }
    }
}
