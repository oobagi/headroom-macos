import Foundation

@main
struct HeadroomTest {
    @MainActor static func main() throws {
        for (memory, high, critical) in [(8.0, 4.0, 9.0), (16, 9, 18), (18, 10, 20), (64, 35, 70)] {
            precondition(Level.levels(memoryGB: memory) == (high, critical))
        }

        let area = CGRect(x: 0, y: 0, width: 300, height: 200)
        let tiles = treemap([6, 3, 2, 1], in: area)
        precondition(abs(tiles.reduce(0) { $0 + $1.width * $1.height } - 60000) < 0.01)
        precondition(tiles.allSatisfy { area.insetBy(dx: -0.01, dy: -0.01).contains($0) })
        precondition(abs(tiles[0].width * tiles[0].height - 30000) < 0.01)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-test-\(ProcessInfo.processInfo.processIdentifier)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let make = { (path: String) in try FileManager.default.createDirectory(at: folder.appendingPathComponent(path), withIntermediateDirectories: true) }
        try make("shop/.git"); try make("shop/web/src"); try make("trees/fix-cart/web"); try make("loose")
        try "gitdir: /code/shop/.git/worktrees/fix-cart\n".write(to: folder.appendingPathComponent("trees/fix-cart/.git"), atomically: true, encoding: .utf8)
        precondition(repository(containing: folder.path + "/shop/web/src") == "shop")
        precondition(repository(containing: folder.path + "/trees/fix-cart/web") == "shop")
        precondition(repository(containing: folder.path + "/loose") == nil)

        let history = History(url: folder.appendingPathComponent("history.csv"))
        let now = Date()
        for minute in 0..<120 { history.add(Sample(time: now.addingTimeInterval(Double(minute - 120) * 60), swap: Double(minute), pressure: .normal)) }
        let hour = history.series(seconds: 3600, buckets: 30, now: now)
        precondition(hour.points.count <= 31 && hour.points.map(\.swap).max() == 119 && hour.runs.count == 1)
        precondition(History(url: folder.appendingPathComponent("history.csv")).samples.count == 120)
        print("Swap levels, treemap, project names and history passed.")
    }
}
