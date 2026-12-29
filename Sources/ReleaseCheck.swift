import Foundation

struct PublishedRelease: Decodable {
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let body: String?
    struct Asset: Decodable { let name: String }
    let assets: [Asset]

    func newerTestedVersion(than installed: String) -> String? {
        guard tag_name.first == "v" else { return nil }
        let version = String(tag_name.dropFirst())
        func components(_ value: String) -> [Int]? {
            let parts = value.split(separator: ".", omittingEmptySubsequences: false)
            let numbers = parts.compactMap { Int($0) }
            guard numbers.count == 3, numbers.map(String.init).joined(separator: ".") == value,
                  numbers.allSatisfy({ $0 >= 0 }) else { return nil }
            return numbers
        }
        guard !draft, !prerelease, let old = components(installed), let new = components(version),
              old.lexicographicallyPrecedes(new),
              body?.contains("<!-- colibri-macos-tested -->") == true,
              assets.contains(where: { $0.name == "Colibri-\(version)-arm64.zip" }) else { return nil }
        return version
    }

    static func latest(than installed: String) async -> String? {
        let url = URL(string: "https://api.github.com/repos/Satoru-ita/colibri-macos/releases/latest")!
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return try JSONDecoder().decode(Self.self, from: data).newerTestedVersion(than: installed)
        } catch { return nil }
    }
}
