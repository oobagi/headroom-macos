import Foundation

@main
struct UpdateTest {
    static func main() throws {
        func available(_ tag: String, name: String = "Headroom.zip", digest: String? = "sha256:test") -> Bool {
            let asset = Release.Asset(name: name, digest: digest)
            return Release(tag_name: tag, assets: [asset]).isNewer(than: "1.1.9", archive: "Headroom.zip")
        }

        precondition(available("v1.1.10"))
        precondition(available("v2.0.0"))
        precondition(!available("v1.1.9"))
        precondition(!available("v1.1.8"))
        precondition(!available("v1.2.0-beta"))
        precondition(!available("v1.2.0", name: "source.zip"))
        precondition(!available("v1.2.0", digest: nil))
        print("Update versions and asset selection passed.")
    }
}
