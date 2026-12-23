import AppKit
import CryptoKit

struct Release: Decodable {
    struct Asset: Decodable {
        let name: String
        let digest: String?
    }

    let tag_name: String
    let assets: [Asset]
    var version: String { String(tag_name.dropFirst()) }
    static let page = App.page.appending(path: "releases/latest")

    func isNewer(than current: String, archive: String = "\(App.name).zip") -> Bool {
        tag_name.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil &&
            version.compare(current, options: .numeric) == .orderedDescending &&
            assets.contains { $0.name == archive && $0.digest != nil }
    }

    static func latest(refresh: Bool = false) async throws -> Release {
        let url = URL(string: "https://api.github.com/repos/\(App.repository)/releases/latest")!
        return try JSONDecoder().decode(Release.self, from: await fetch(url, refresh: refresh))
    }

    private static func fetch(_ url: URL, refresh: Bool = false) async throws -> Data {
        var request = URLRequest(url: url)
        if refresh { request.cachePolicy = .reloadIgnoringLocalCacheData }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    func install(over app: URL) async throws {
        let zip = "\(App.name).zip"
        let url = Release.page.deletingLastPathComponent().appending(path: "download/\(tag_name)/\(zip)")
        let data = try await Self.fetch(url)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard assets.contains(where: { $0.name == zip && $0.digest == "sha256:" + hash })
        else { throw URLError(.cannotDecodeContentData) }

        let files = FileManager.default
        let stage = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                  appropriateFor: app, create: true)
        var cleanup = true
        defer { if cleanup { try? files.removeItem(at: stage) } }
        let archive = stage.appending(path: zip)
        try data.write(to: archive)
        let unpack = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-x", "-k", archive.path, stage.path])
        unpack.waitUntilExit()
        let candidate = stage.appending(path: "\(App.name).app")
        guard unpack.terminationStatus == 0, Self.trusted(candidate),
              Bundle(url: candidate)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version
        else { throw CocoaError(.fileReadCorruptFile) }

        guard renamex_np(app.path, candidate.path, UInt32(RENAME_SWAP)) == 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        do {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        } catch {
            cleanup = renamex_np(app.path, candidate.path, UInt32(RENAME_SWAP)) == 0
            throw error
        }
    }

    private static func trusted(_ url: URL) -> Bool {
        var running: SecStaticCode?
        var requirement: SecRequirement?
        var candidate: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &running) == errSecSuccess, let running,
              SecCodeCopyDesignatedRequirement(running, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(url as CFURL, [], &candidate) == errSecSuccess, let candidate
        else { return false }
        return SecStaticCodeCheckValidity(candidate, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), requirement) == errSecSuccess
    }
}

@MainActor
final class Updater: ObservableObject {
    @Published private(set) var release: Release?
    @Published private(set) var installing = false
    @Published private(set) var failed = false

    private(set) var checking = false

    func check(manual: Bool = false) async throws {
        guard !checking, !installing else { return }
        checking = true
        defer { checking = false }
        let latest = try await Release.latest(refresh: manual)
        guard !installing else { return }
        release = latest.isNewer(than: App.version) ? latest : nil
        failed = false
    }

    init() {
        Task { [weak self] in
            while self != nil {
                if UserDefaults.standard.object(forKey: Key.autoUpdate) as? Bool ?? true { try? await self?.check() }
                do { try await Task.sleep(for: .seconds(24 * 3600), tolerance: .seconds(60)) }
                catch { return }
            }
        }
    }

    func install() {
        guard let release, !installing else { return }
        installing = true
        Task {
            do {
                try await release.install(over: Bundle.main.bundleURL)
                NSApp.terminate(nil)
            } catch {
                installing = false
                failed = true
            }
        }
    }
}
