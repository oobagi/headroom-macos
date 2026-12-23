import Foundation

struct Sample {
    var time: Date
    var swap: Double
    var pressure: Pressure
}

/// One day of samples, appended to disk as they arrive so they survive a crash.
final class History {
    private(set) var samples: [Sample] = []
    private var file: FileHandle?
    private let url: URL

    init(url: URL) {
        self.url = url
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let dayAgo = Date().addingTimeInterval(-86400)
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        samples = text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: ",")
            guard parts.count == 3, let time = Double(parts[0]), let swap = Double(parts[1]),
                  let level = Int(parts[2]), let pressure = Pressure(rawValue: level) else { return nil }
            let date = Date(timeIntervalSince1970: time)
            return date > dayAgo ? Sample(time: date, swap: swap, pressure: pressure) : nil
        }
        rewrite()
    }

    static var standard: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Headroom/history.csv")
    }

    func add(_ sample: Sample) {
        samples.append(sample)
        // Trim an hour at a time so the file is rarely rewritten.
        if let first = samples.first, sample.time.timeIntervalSince(first.time) > 90000 {
            let dayAgo = sample.time.addingTimeInterval(-86400)
            samples.removeAll { $0.time < dayAgo }
            rewrite()
        } else {
            try? file?.write(contentsOf: Data(line(sample).utf8))
        }
    }

    private func line(_ s: Sample) -> String {
        String(format: "%.0f,%.3f,%d\n", s.time.timeIntervalSince1970, s.swap, s.pressure.rawValue)
    }

    private func rewrite() {
        try? file?.close()
        try? samples.map(line).joined().write(to: url, atomically: true, encoding: .utf8)
        file = try? FileHandle(forWritingTo: url)
        _ = try? file?.seekToEnd()
    }

    /// The samples in a window, reduced to at most `buckets` points. Each point keeps the worst value in its slice.
    func series(seconds: TimeInterval, buckets: Int, now: Date) -> Series {
        let earliest = now.addingTimeInterval(-seconds)
        let from = samples.firstIndex { $0.time >= earliest } ?? samples.endIndex
        let window = samples[from...]
        let start = min(window.first?.time ?? now, now.addingTimeInterval(-300))
        let slice = now.timeIntervalSince(start) / Double(buckets)
        var points: [Sample] = []
        var current = -1
        for sample in window {
            let bucket = Int(sample.time.timeIntervalSince(start) / slice)
            if bucket == current, let last = points.last {
                points[points.count - 1].swap = max(last.swap, sample.swap)
                if sample.pressure.rawValue > last.pressure.rawValue { points[points.count - 1].pressure = sample.pressure }
            } else {
                points.append(sample)
                current = bucket
            }
        }
        return Series(points: points, start: start, end: now, gap: max(90, slice * 2.5))
    }
}

struct Series {
    var points: [Sample] = []
    var start = Date()
    var end = Date()
    /// Points further apart than this mean the Mac was asleep or off, so the line breaks.
    var gap = 90.0

    func x(_ time: Date) -> Double { time.timeIntervalSince(start) / max(1, end.timeIntervalSince(start)) }

    var runs: [[Sample]] {
        points.reduce(into: []) { runs, point in
            if let last = runs.last?.last, point.time.timeIntervalSince(last.time) <= gap {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
        }
    }

    func nearest(_ fraction: Double) -> Sample? {
        points.min { abs(x($0.time) - fraction) < abs(x($1.time) - fraction) }
    }
}
