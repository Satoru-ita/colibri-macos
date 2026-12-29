import Foundation

@main struct ReleaseCheckTests {
    static func main() {
        func result(_ tag: String = "v0.18.0", draft: Bool = false, preview: Bool = false,
                    notes: String = "<!-- colibri-macos-tested -->", file: String = "Colibri-0.18.0-arm64.zip") -> String? {
            PublishedRelease(tag_name: tag, draft: draft, prerelease: preview, body: notes,
                             assets: [.init(name: file)]).newerTestedVersion(than: "0.17.0")
        }
        precondition(result() == "0.18.0")
        precondition(result("v0.17.0", file: "Colibri-0.17.0-arm64.zip") == nil)
        precondition(result("v0.9.0", file: "Colibri-0.9.0-arm64.zip") == nil)
        precondition(result("v0.18.0-beta") == nil && result(draft: true) == nil)
        precondition(result(preview: true) == nil && result(notes: "") == nil && result(file: "src.zip") == nil)
    }
}
